<?php
declare(strict_types=1);

// Pure helpers for api/talent_feed.php GET: scope ("Senin için" / "Takip")
// and offset-cursor paging. No DB access, tested in tests/php/feed_paging_test.php.

const FEED_PAGE_SIZE  = 20;
const FEED_MAX_OFFSET = 1000; // deeper than any real scroll; bounds OFFSET cost

/** "foryou" (default) or "following"; null for anything else. */
function feed_scope(string $raw): ?string
{
    $raw = strtolower(trim($raw));
    if ($raw === '' || $raw === 'foryou') {
        return 'foryou';
    }
    return $raw === 'following' ? 'following' : null;
}

/** Offset encoded in the opaque cursor; '' is the first page, null if invalid. */
function feed_cursor_offset(string $raw): ?int
{
    $raw = trim($raw);
    if ($raw === '') {
        return 0;
    }
    if (!preg_match('/^\d{1,5}$/', $raw)) {
        return null;
    }
    $offset = (int)$raw;
    return $offset <= FEED_MAX_OFFSET ? $offset : null;
}

/**
 * Cursor for the next page. Callers fetch FEED_PAGE_SIZE + 1 rows: when the
 * extra row came back there is more, otherwise this was the last page.
 */
function feed_next_cursor(int $offset, int $fetched, int $pageSize = FEED_PAGE_SIZE): ?string
{
    if ($fetched <= $pageSize) {
        return null;
    }
    $next = $offset + $pageSize;
    return $next <= FEED_MAX_OFFSET ? (string)$next : null;
}

/**
 * ORDER BY for a scope: best first for "Senin için", newest first for "Takip".
 * $t qualifies the columns ("p.") when the query joins other tables. With
 * $ranked the quality score (includes/feed-rank.php) leads; posts not scored
 * yet (rank_score 0) keep the old trending order among themselves.
 */
function feed_order_sql(string $scope, string $t = '', bool $ranked = false): string
{
    if ($scope === 'following') {
        return " ORDER BY {$t}created_at DESC, {$t}id DESC";
    }
    return ' ORDER BY ' . ($ranked ? "{$t}rank_score DESC, " : '')
        . "{$t}trending_score DESC, {$t}likes_count DESC, {$t}created_at DESC, {$t}id DESC";
}

/** Counted views per client per minute; a fast swiper sees ~1 video a second. */
const FEED_VIEW_RATE_PER_MIN = 120;

/**
 * Dedupe key for talent_post_views: one view per viewer per post per day.
 * Signed-in viewers count once across devices; guests per session. The raw
 * session id never reaches the database. Null when there is nothing to key on.
 */
function feed_view_key(int $userId, string $sessionId): ?string
{
    if ($userId > 0) {
        return hash('sha256', 'u:' . $userId);
    }
    if (!preg_match('/^[A-Za-z0-9,-]{16,128}$/', $sessionId)) {
        return null;
    }
    return hash('sha256', 's:' . $sessionId);
}

/** Restricts talent_posts to authors the viewer follows (viewer bound to $param). */
function feed_following_filter_sql(string $param): string
{
    if (!preg_match('/^:[a-z_]+$/', $param)) {
        throw new InvalidArgumentException('Invalid placeholder.');
    }
    return 'EXISTS (SELECT 1 FROM pro_follows pf
                    WHERE pf.follower_user_id = ' . $param . '
                      AND pf.target_user_id = talent_posts.author_user_id)';
}

/**
 * Parses and validates all 12 feed filter query parameters (`SUNUCU_UCLARI_PR1.md`).
 *
 * @param array<string,mixed> $query
 * @return array{
 *   q:string, cluster:string, city:string, sort:string, partType:string,
 *   distanceKm:?int, minPriceKurus:?int, maxPriceKurus:?int, minRating:?float,
 *   currency:string, openNow:bool, verifiedOnly:bool,
 *   eInvoice:bool, installment12:bool, warranty24m:bool, escrowProtected:bool,
 *   signature:string
 * }
 */
function parse_feed_filters(array $query): array
{
    $q       = mb_substr(trim(preg_replace('/[\x00-\x1F\x7F]+/u', ' ', (string)($query['q'] ?? '')) ?? ''), 0, 80);
    $cluster = trim((string)($query['cluster'] ?? ''));
    if ($cluster !== '' && preg_match('/^[A-Za-z0-9_-]{2,40}$/', $cluster) !== 1) {
        $cluster = '';
    }
    $city = mb_substr(trim((string)($query['city'] ?? '')), 0, 80);

    $sortRaw = strtolower(trim((string)($query['sort'] ?? 'popular')));
    $sort    = in_array($sortRaw, ['popular', 'cheapest', 'fastest', 'nearest'], true) ? $sortRaw : 'popular';

    $partRaw  = strtolower(trim((string)($query['partType'] ?? '')));
    $partType = match ($partRaw) {
        'original'   => 'ORIGINAL',
        'equivalent' => 'EQUIVALENT',
        default      => '',
    };

    $distRaw    = filter_var($query['distanceKm'] ?? ($query['radiusKm'] ?? null), FILTER_VALIDATE_INT);
    $distanceKm = is_int($distRaw) && $distRaw > 0 && $distRaw <= 500 ? $distRaw : null;

    $minPrice = filter_var($query['minPriceKurus'] ?? null, FILTER_VALIDATE_INT);
    $maxPrice = filter_var($query['maxPriceKurus'] ?? null, FILTER_VALIDATE_INT);
    $minPriceKurus = is_int($minPrice) && $minPrice >= 0 ? $minPrice : null;
    $maxPriceKurus = is_int($maxPrice) && $maxPrice >= 0 ? $maxPrice : null;

    $minRatingRaw = $query['minRating'] ?? null;
    $minRating    = is_numeric($minRatingRaw) ? max(0.0, min(5.0, (float)$minRatingRaw)) : null;
    if ($minRating !== null && $minRating <= 0.0) {
        $minRating = null;
    }

    $currRaw  = strtoupper(trim((string)($query['currency'] ?? '')));
    $currency = in_array($currRaw, ['TRY', 'USD', 'EUR'], true) ? $currRaw : '';

    $flag = static fn(string $k): bool => in_array(strtolower(trim((string)($query[$k] ?? '0'))), ['1', 'true'], true);
    $openNow         = $flag('openNow') || $flag('open');
    $verifiedOnly    = $flag('verifiedOnly') || $flag('myk');
    $eInvoice        = $flag('eInvoice') || $flag('einvoice');
    $installment12   = $flag('installment12');
    $warranty24m     = $flag('warranty24m') || $flag('warranty');
    $escrowProtected = $flag('escrowProtected') || $flag('escrow');

    $sigParts = [
        $q, $cluster, mb_strtolower($city), $sort, $partType, (string)($distanceKm ?? ''),
        (string)($minPriceKurus ?? ''), (string)($maxPriceKurus ?? ''), (string)($minRating ?? ''),
        $currency, $openNow ? '1' : '0', $verifiedOnly ? '1' : '0',
        $eInvoice ? '1' : '0', $installment12 ? '1' : '0', $warranty24m ? '1' : '0', $escrowProtected ? '1' : '0',
    ];

    return [
        'q'               => $q,
        'cluster'         => $cluster,
        'city'            => $city,
        'sort'            => $sort,
        'partType'        => $partType,
        'distanceKm'      => $distanceKm,
        'minPriceKurus'   => $minPriceKurus,
        'maxPriceKurus'   => $maxPriceKurus,
        'minRating'       => $minRating,
        'currency'        => $currency,
        'openNow'         => $openNow,
        'verifiedOnly'    => $verifiedOnly,
        'eInvoice'        => $eInvoice,
        'installment12'   => $installment12,
        'warranty24m'     => $warranty24m,
        'escrowProtected' => $escrowProtected,
        'signature'       => implode(';', $sigParts),
    ];
}

/**
 * Custom ORDER BY when a non-default sort (`cheapest`, `fastest`, `nearest`) is active.
 */
function feed_filtered_order_sql(string $scope, string $sort, string $t = '', bool $ranked = false): string
{
    return match ($sort) {
        'cheapest' => " ORDER BY {$t}starting_price_kurus ASC, {$t}trending_score DESC, {$t}id DESC",
        'fastest'  => " ORDER BY COALESCE(sp.response_time_minutes, 999) ASC, {$t}trending_score DESC, {$t}id DESC",
        default    => feed_order_sql($scope, $t, $ranked),
    };
}
