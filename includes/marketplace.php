<?php
declare(strict_types=1);

/**
 * Marketplace search helpers shared by api/search_marketplace.php.
 * Pure functions: unit-tested without a database (tests/php/marketplace_test.php).
 *
 * Sort codes the mobile app sends (MarketplaceSort in Flutter):
 *   TRENDING | PRICE_ASC | FASTEST_ETA | RATING_DESC
 * Older clients still send PRICE / RESPONSE_TIME; they are kept as aliases.
 * Anything else falls back to TRENDING.
 */

const MARKETPLACE_SORT_TRENDING    = 'TRENDING';
const MARKETPLACE_SORT_PRICE_ASC   = 'PRICE_ASC';
const MARKETPLACE_SORT_FASTEST_ETA = 'FASTEST_ETA';
const MARKETPLACE_SORT_RATING_DESC = 'RATING_DESC';

/** Canonical codes, in the order the app lists them. */
const MARKETPLACE_SORT_CODES = [
    MARKETPLACE_SORT_TRENDING,
    MARKETPLACE_SORT_PRICE_ASC,
    MARKETPLACE_SORT_FASTEST_ETA,
    MARKETPLACE_SORT_RATING_DESC,
];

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
 */
function marketplace_sort_sql(mixed $code): string
{
    switch (marketplace_sort_code($code)) {
        case MARKETPLACE_SORT_PRICE_ASC:
            return ' ORDER BY t.starting_price_kurus ASC, t.trending_score DESC';
        case MARKETPLACE_SORT_FASTEST_ETA:
            return ' ORDER BY COALESCE(p.response_time_minutes, 15) ASC, t.trending_score DESC';
        case MARKETPLACE_SORT_RATING_DESC:
            return ' ORDER BY COALESCE(p.rating_avg, 0) DESC, COALESCE(p.rating_count, 0) DESC, t.trending_score DESC';
        default:
            return ' ORDER BY t.trending_score DESC, t.likes_count DESC';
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
 * WHERE fragment + bound params for the free-text query. One placeholder per
 * LIKE because PDO with ATTR_EMULATE_PREPARES=false rejects a name bound more
 * than once. Returns ['', []] for an empty query.
 *
 * @return array{0: string, 1: array<string,string>}
 */
function marketplace_query_sql(string $query): array
{
    $q = trim($query);
    if ($q === '') {
        return ['', []];
    }
    $like = '%' . $q . '%';
    return [
        ' AND (t.skill_title LIKE :q1 OR t.description LIKE :q2 OR t.pro_handle LIKE :q3)',
        [':q1' => $like, ':q2' => $like, ':q3' => $like],
    ];
}
