<?php
declare(strict_types=1);

/**
 * Marketplace search helpers shared by api/search_marketplace.php.
 * Pure functions: unit-tested without a database (tests/php/marketplace_test.php).
 *
 * Sort codes the mobile app sends (MarketplaceSort in Flutter):
 *   TRENDING | PRICE_ASC | PRICE_DESC | FASTEST_ETA | RATING_DESC | MOST_HIRED | NEWEST
 * Older clients still send PRICE / RESPONSE_TIME; they are kept as aliases.
 * Anything else falls back to TRENDING.
 *
 * Filters (GET parameters of api/search_marketplace.php):
 *   cluster, profession (pro_social_profiles.profession_title), service (text
 *   match on the post), city, district, onlyOpen, onlyDuty, onlyKyc,
 *   onlyEfatura, minPriceTl, maxPriceTl, minRating, maxResponseMinutes,
 *   workMode, minWarrantyMonths, minRatingCount, minHires, mediaType,
 *   joinedWithinDays.
 */

const MARKETPLACE_SORT_TRENDING    = 'TRENDING';
const MARKETPLACE_SORT_PRICE_ASC   = 'PRICE_ASC';
const MARKETPLACE_SORT_PRICE_DESC  = 'PRICE_DESC';
const MARKETPLACE_SORT_FASTEST_ETA = 'FASTEST_ETA';
const MARKETPLACE_SORT_RATING_DESC = 'RATING_DESC';
const MARKETPLACE_SORT_MOST_HIRED  = 'MOST_HIRED';
const MARKETPLACE_SORT_MOST_LIKED  = 'MOST_LIKED';
const MARKETPLACE_SORT_NEWEST      = 'NEWEST';

/** Canonical codes, in the order the app lists them. */
const MARKETPLACE_SORT_CODES = [
    MARKETPLACE_SORT_TRENDING,
    MARKETPLACE_SORT_RATING_DESC,
    MARKETPLACE_SORT_FASTEST_ETA,
    MARKETPLACE_SORT_PRICE_ASC,
    MARKETPLACE_SORT_PRICE_DESC,
    MARKETPLACE_SORT_MOST_HIRED,
    MARKETPLACE_SORT_MOST_LIKED,
    MARKETPLACE_SORT_NEWEST,
];

/** pro_social_profiles.work_mode values the workMode filter accepts. */
const MARKETPLACE_WORK_MODES = ['ONSITE', 'REMOTE', 'WORKSHOP', 'HYBRID'];

/** talent_posts.media_type values the mediaType filter accepts. */
const MARKETPLACE_MEDIA_TYPES = ['VIDEO', 'PHOTO'];

/** Longest "joined within" window (days). */
const MARKETPLACE_MAX_JOINED_DAYS = 365;

/** Longest warranty filter (months), same cap as the profile editor. */
const MARKETPLACE_MAX_WARRANTY_MONTHS = 60;

/** Cap for the "at least N reviews / jobs" filters. */
const MARKETPLACE_MAX_COUNT_FILTER = 100000;

/** Longest response-time filter accepted (one week, minutes). */
const MARKETPLACE_MAX_RESPONSE_MINUTES = 10080;

/** Longest free-text filter value (profession, district, service). */
const MARKETPLACE_TEXT_FILTER_MAX = 80;

/** Legacy / short spellings → canonical code. */
const MARKETPLACE_SORT_ALIASES = [
    'PRICE'         => MARKETPLACE_SORT_PRICE_ASC,
    'RESPONSE_TIME' => MARKETPLACE_SORT_FASTEST_ETA,
    'RATING'        => MARKETPLACE_SORT_RATING_DESC,
];

/** Lowest / highest value `minRating` may take (pro_social_profiles.rating_avg is 0..5). */
const MARKETPLACE_MIN_RATING_MAX = 5.0;

/**
 * Normalises a raw `sortBy` value (any case, surrounding spaces, alias) to a
 * canonical code; unknown or empty input becomes TRENDING.
 */
function marketplace_sort_code(mixed $raw): string
{
    $code = strtoupper(trim((string)$raw));
    if ($code === '') {
        return MARKETPLACE_SORT_TRENDING;
    }
    $code = MARKETPLACE_SORT_ALIASES[$code] ?? $code;
    return in_array($code, MARKETPLACE_SORT_CODES, true) ? $code : MARKETPLACE_SORT_TRENDING;
}

/**
 * ORDER BY clause (with the leading keyword, no trailing LIMIT) for a sort
 * code. Aliases and unknown codes are resolved through marketplace_sort_code().
 * Table aliases match api/search_marketplace.php: t = talent_posts,
 * p = pro_social_profiles.
 *
 * With $ranked (USTANOMI_FEED_RANK=1, includes/feed-rank.php) the quality
 * score leads the default order and breaks ties in the others; posts not
 * scored yet (rank_score 0) keep the old trending order among themselves.
 * What the user chose to sort by is never overridden.
 */
function marketplace_sort_sql(mixed $code, bool $ranked = false): string
{
    $tie = ($ranked ? 't.rank_score DESC, ' : '') . 't.trending_score DESC';
    switch (marketplace_sort_code($code)) {
        case MARKETPLACE_SORT_PRICE_ASC:
            return ' ORDER BY t.starting_price_kurus ASC, ' . $tie;
        case MARKETPLACE_SORT_FASTEST_ETA:
            return ' ORDER BY COALESCE(p.response_time_minutes, 15) ASC, ' . $tie;
        case MARKETPLACE_SORT_RATING_DESC:
            return ' ORDER BY COALESCE(p.rating_avg, 0) DESC, COALESCE(p.rating_count, 0) DESC, ' . $tie;
        case MARKETPLACE_SORT_PRICE_DESC:
            return ' ORDER BY t.starting_price_kurus DESC, ' . $tie;
        case MARKETPLACE_SORT_MOST_HIRED:
            return ' ORDER BY t.work_requests_count DESC, ' . $tie;
        case MARKETPLACE_SORT_MOST_LIKED:
            return ' ORDER BY t.likes_count DESC, ' . $tie;
        case MARKETPLACE_SORT_NEWEST:
            return ' ORDER BY t.created_at DESC, t.id DESC';
        default:
            return ' ORDER BY ' . $tie . ', t.likes_count DESC';
    }
}

/**
 * Parses the `minRating` GET parameter. Returns null when absent, empty,
 * non-numeric or not positive (= no filter); otherwise a float clamped to 0..5.
 */
function marketplace_min_rating(mixed $raw): ?float
{
    if ($raw === null) {
        return null;
    }
    $s = str_replace(',', '.', trim((string)$raw));
    if ($s === '' || !is_numeric($s)) {
        return null;
    }
    $v = (float)$s;
    if ($v <= 0.0) {
        return null;
    }
    return min($v, MARKETPLACE_MIN_RATING_MAX);
}

/**
 * `%value%` for a LIKE with the user's own `%`, `_` and `\` escaped, so a
 * search for "100%" does not become a wildcard (MySQL's default ESCAPE is `\`).
 */
function marketplace_like(string $value): string
{
    return '%' . addcslashes($value, '\\%_') . '%';
}

/**
 * WHERE fragment + bound params for the free-text query: post title,
 * description, handle, and the pro's profession / city / district (the search
 * box promises "hizmet, usta veya ilçe"). One placeholder per LIKE because PDO
 * with ATTR_EMULATE_PREPARES=false rejects a name bound more than once.
 * Returns ['', []] for an empty query.
 *
 * @return array{0: string, 1: array<string,string>}
 */
function marketplace_query_sql(string $query): array
{
    $q = trim($query);
    if ($q === '') {
        return ['', []];
    }
    $like = marketplace_like($q);
    return [
        ' AND (t.skill_title LIKE :q1 OR t.description LIKE :q2 OR t.pro_handle LIKE :q3'
            . ' OR p.profession_title LIKE :q4 OR p.city LIKE :q5 OR p.district LIKE :q6)',
        [':q1' => $like, ':q2' => $like, ':q3' => $like, ':q4' => $like, ':q5' => $like, ':q6' => $like],
    ];
}

/**
 * Whether a profile counts as open at the given Türkiye hour (0..23):
 * OPEN / ON_DUTY_24_7 always, CLOSED never, AUTO inside [open_hour, close_hour).
 * Same rule as marketplace_open_now_sql(), for the per-row `isOpenNow` flag.
 */
function marketplace_is_open_now(?string $mode, int $openHour, int $closeHour, int $hourTrt): bool
{
    switch ((string)$mode) {
        case 'OPEN':
        case 'ON_DUTY_24_7':
            return true;
        case 'AUTO':
            return $hourTrt >= $openHour && $hourTrt < $closeHour;
        default:
            return false;
    }
}

/** Current hour in Türkiye (TRT = UTC+3, no daylight saving). */
function marketplace_hour_trt(?int $now = null): int
{
    return (int)gmdate('G', ($now ?? time()) + 3 * 3600);
}

/**
 * A service chip ("Su kaçağı tespiti") matched against the post title and
 * description only (not the handle). Placeholders :s1/:s2 so it can sit next
 * to marketplace_query_sql() in the same statement. Returns ['', []] when empty.
 *
 * @return array{0: string, 1: array<string,string>}
 */
function marketplace_service_sql(string $service): array
{
    $s = marketplace_text_filter($service);
    if ($s === '') {
        return ['', []];
    }
    $like = marketplace_like($s);
    return [
        ' AND (t.skill_title LIKE :s1 OR t.description LIKE :s2)',
        [':s1' => $like, ':s2' => $like],
    ];
}

/**
 * Normalises a free-text filter value (profession title, district, service):
 * trimmed, inner whitespace collapsed, cut at MARKETPLACE_TEXT_FILTER_MAX.
 * 'ALL' (any case) means "no filter" and becomes ''.
 */
function marketplace_text_filter(mixed $raw): string
{
    $v = preg_replace('/\s+/u', ' ', trim((string)$raw)) ?? '';
    if ($v === '' || strtoupper($v) === 'ALL') {
        return '';
    }
    return mb_substr($v, 0, MARKETPLACE_TEXT_FILTER_MAX);
}

/**
 * Parses a TL amount from a GET parameter into kuruş. Accepts "2500",
 * "2.500" (thousands dot) and "2500,50" (decimal comma). Returns null for
 * absent, empty, non-numeric or non-positive input (= no filter).
 */
function marketplace_price_kurus(mixed $raw): ?int
{
    if ($raw === null) {
        return null;
    }
    $s = trim((string)$raw);
    if ($s === '') {
        return null;
    }
    // "2.500,50" → "2500.50"; "2.500" → "2500"; "2500.50" stays a decimal.
    if (str_contains($s, ',')) {
        $s = str_replace('.', '', $s);
        $s = str_replace(',', '.', $s);
    } elseif (preg_match('/^\d{1,3}(\.\d{3})+$/', $s) === 1) {
        $s = str_replace('.', '', $s);
    }
    if (!is_numeric($s)) {
        return null;
    }
    $tl = (float)$s;
    if ($tl <= 0.0) {
        return null;
    }
    $kurus = (int)round($tl * 100);
    return $kurus > 0 ? $kurus : null;
}

/**
 * [minKurus, maxKurus] for the minPriceTl/maxPriceTl parameters. A reversed
 * pair (min > max) is treated as a typo and swapped, never as an empty range.
 *
 * @return array{0: ?int, 1: ?int}
 */
function marketplace_price_range(mixed $minRaw, mixed $maxRaw): array
{
    $min = marketplace_price_kurus($minRaw);
    $max = marketplace_price_kurus($maxRaw);
    if ($min !== null && $max !== null && $min > $max) {
        return [$max, $min];
    }
    return [$min, $max];
}

/**
 * Parses maxResponseMinutes: null for absent/empty/non-numeric/non-positive,
 * otherwise an int clamped to 1..MARKETPLACE_MAX_RESPONSE_MINUTES.
 */
function marketplace_max_response_minutes(mixed $raw): ?int
{
    if ($raw === null) {
        return null;
    }
    $s = trim((string)$raw);
    if ($s === '' || !is_numeric($s)) {
        return null;
    }
    $n = (int)floor((float)$s);
    if ($n <= 0) {
        return null;
    }
    return min($n, MARKETPLACE_MAX_RESPONSE_MINUTES);
}

/**
 * Normalises the workMode parameter: a canonical mode or null (= any).
 */
function marketplace_work_mode(mixed $raw): ?string
{
    $m = strtoupper(trim((string)$raw));
    return in_array($m, MARKETPLACE_WORK_MODES, true) ? $m : null;
}

/**
 * WHERE fragment for a work mode. A customer asking for on-site or remote
 * work is also served by HYBRID pros; WORKSHOP and HYBRID are exact. No
 * placeholders (values come from MARKETPLACE_WORK_MODES). '' for null.
 */
function marketplace_work_mode_sql(?string $mode): string
{
    switch ($mode) {
        case 'ONSITE':
        case 'REMOTE':
            return ' AND COALESCE(p.work_mode, "ONSITE") IN ("' . $mode . '", "HYBRID")';
        case 'WORKSHOP':
        case 'HYBRID':
            return ' AND p.work_mode = "' . $mode . '"';
        default:
            return '';
    }
}

/** Normalises mediaType: VIDEO | PHOTO | null (= any). */
function marketplace_media_type(mixed $raw): ?string
{
    $m = strtoupper(trim((string)$raw));
    return in_array($m, MARKETPLACE_MEDIA_TYPES, true) ? $m : null;
}

/**
 * Parses a "at least N" integer filter (minWarrantyMonths, minRatingCount,
 * minHires, joinedWithinDays): null for absent/empty/non-numeric/non-positive,
 * otherwise an int floored and clamped to 1..$max.
 */
function marketplace_min_int(mixed $raw, int $max): ?int
{
    if ($raw === null) {
        return null;
    }
    $s = trim((string)$raw);
    if ($s === '' || !is_numeric($s)) {
        return null;
    }
    $n = (int)floor((float)$s);
    if ($n <= 0) {
        return null;
    }
    return min($n, $max);
}

/**
 * WHERE fragment for "open now": OPEN and ON_DUTY_24_7 always; AUTO when the
 * clock is inside [open_hour, close_hour). Hours are stored as Türkiye local
 * time (TRT = UTC+3, no daylight saving) while MySQL runs on UTC, hence +3.
 * No placeholders. Table alias p = pro_social_profiles.
 */
function marketplace_open_now_sql(): string
{
    $hour = '((HOUR(UTC_TIMESTAMP()) + 3) % 24)';
    return ' AND (p.availability_mode IN ("OPEN", "ON_DUTY_24_7")'
        . ' OR (p.availability_mode = "AUTO" AND ' . $hour . ' >= p.open_hour AND ' . $hour . ' < p.close_hour))';
}
