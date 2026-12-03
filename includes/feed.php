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
