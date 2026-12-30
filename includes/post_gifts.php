<?php
declare(strict_types=1);

/**
 * Gifts on showcase posts ("İş hediyeleri"): not only live streams, a post
 * earns the right to receive gifts once the work behind it is proven. The
 * level comes from the post's likes OR the pro's finished jobs, and only a
 * KYC-verified pro can receive anything.
 *
 *   BRONZE  100 likes  or   5 jobs  -> STANDARD gifts
 *   SILVER  1000 likes or  25 jobs  -> + PRO gifts
 *   GOLD    10000 likes or 100 jobs -> + LEGEND gifts
 *
 * The catalog is the live one (includes/live_gifts.php): same artwork, same
 * jeton prices, same 85/15 split. Sending is closed until the jeton wallet
 * (in-app purchase) exists: see post_gifts_sending_enabled().
 * Mirrored in flutter_app/lib/features/gifts/post_gifts.dart.
 */

require_once __DIR__ . '/live_gifts.php';

const POST_GIFT_LEVELS = [
    'BRONZE' => ['likes' => 100,   'jobs' => 5,   'tiers' => ['STANDARD']],
    'SILVER' => ['likes' => 1000,  'jobs' => 25,  'tiers' => ['STANDARD', 'PRO']],
    'GOLD'   => ['likes' => 10000, 'jobs' => 100, 'tiers' => ['STANDARD', 'PRO', 'LEGEND']],
];

/** Lowest level that unlocks a gift tier. */
const POST_GIFT_TIER_LEVEL = ['STANDARD' => 'BRONZE', 'PRO' => 'SILVER', 'LEGEND' => 'GOLD'];

/** Platform share of a post gift, basis points (same as live: 85% creator). */
const POST_GIFT_PLATFORM_FEE_BPS = 1500;

/** 1 jeton = 50 kuruş (UstanomiDomain.liveCoinValueKurus). */
const POST_GIFT_COIN_KURUS = 50;

/**
 * The post's gift level, or null when it may not receive gifts yet. An
 * unverified pro never receives gifts, however popular the post is.
 */
function post_gift_level(int $likes, int $jobs, bool $verified): ?string
{
    if (!$verified) {
        return null;
    }
    $level = null;
    foreach (POST_GIFT_LEVELS as $code => $rule) {
        if ($likes >= $rule['likes'] || $jobs >= $rule['jobs']) {
            $level = $code;
        }
    }
    return $level;
}

/** Gift tiers a level unlocks ([] for null). @return list<string> */
function post_gift_tiers(?string $level): array
{
    return $level === null ? [] : (POST_GIFT_LEVELS[$level]['tiers'] ?? []);
}

/**
 * Where the post stands and what it takes to climb: level, next level and
 * how many more likes / jobs reach it (0 when there is no next level).
 *
 * @return array{level: ?string, nextLevel: ?string, likesToNext: int, jobsToNext: int, verifiedRequired: bool}
 */
function post_gift_progress(int $likes, int $jobs, bool $verified): array
{
    $level = post_gift_level($likes, $jobs, $verified);
    $codes = array_keys(POST_GIFT_LEVELS);
    $index = $level === null ? -1 : (int)array_search($level, $codes, true);
    $next  = $codes[$index + 1] ?? null;
    $rule  = $next === null ? null : POST_GIFT_LEVELS[$next];
    return [
        'level'            => $level,
        'nextLevel'        => $next,
        'likesToNext'      => $rule === null ? 0 : max(0, $rule['likes'] - $likes),
        'jobsToNext'       => $rule === null ? 0 : max(0, $rule['jobs'] - $jobs),
        'verifiedRequired' => !$verified,
    ];
}

/**
 * The cluster's full ladder with, per gift, the level that unlocks it and
 * whether the given level already does. Cheapest first.
 *
 * @return list<array<string,mixed>>
 */
function post_gift_catalog(string $cluster, ?string $level): array
{
    $unlocked = post_gift_tiers($level);
    $out = [];
    foreach (live_gifts_for_cluster($cluster) as $g) {
        $out[] = $g + [
            'unlockedAt' => POST_GIFT_TIER_LEVEL[$g['tier']] ?? 'GOLD',
            'locked'     => !in_array($g['tier'], $unlocked, true),
        ];
    }
    return $out;
}

/** Whether a gift may be sent to a post of $cluster at $level. */
function post_gift_allowed(string $giftCode, string $cluster, ?string $level): bool
{
    $g = LIVE_GIFT_CATALOG[$giftCode] ?? null;
    return $g !== null
        && live_gift_allowed_on($giftCode, $cluster)
        && in_array($g['tier'], post_gift_tiers($level), true);
}

/**
 * Kuruş-exact split of a gift: gross = coins × quantity × 50 kuruş, platform
 * fee rounded half up, creator gets the rest (fee + net = gross, always).
 *
 * @return array{totalCoins: int, grossKurus: int, platformFeeKurus: int, creatorNetKurus: int}
 */
function post_gift_split(int $coins, int $quantity): array
{
    $totalCoins = $coins * $quantity;
    $gross      = $totalCoins * POST_GIFT_COIN_KURUS;
    $fee        = intdiv($gross * POST_GIFT_PLATFORM_FEE_BPS + 5000, 10000);
    return [
        'totalCoins'       => $totalCoins,
        'grossKurus'       => $gross,
        'platformFeeKurus' => $fee,
        'creatorNetKurus'  => $gross - $fee,
    ];
}

/** Same gate as live gifts: nothing is credited until a wallet debits the sender. */
function post_gifts_sending_enabled(): bool
{
    return live_gifts_sending_enabled();
}

/** Social lists show only the total. The feed also knows the author's status. */
function post_gift_fields(array $row, ?bool $verified = null): array
{
    if (!post_gifts_sending_enabled()) {
        return [];
    }
    $fields = ['totalGiftCoins' => (int)($row['total_gift_coins'] ?? 0)];
    if ($verified !== null) {
        $fields['giftLevel'] = post_gift_level((int)$row['likes_count'], (int)$row['work_requests_count'], $verified);
    }
    return $fields;
}

/** Enrich the profile posts and return only the optional profile fields. */
function profile_gift_fields(array &$posts, bool $verified): array
{
    if (!post_gifts_sending_enabled()) {
        return [];
    }
    $best = null;
    $rank = array_flip(array_keys(POST_GIFT_LEVELS));
    foreach ($posts as $index => $post) {
        $level = post_gift_level((int)$post['likesCount'], (int)$post['workRequestsCount'], $verified);
        $posts[$index]['giftLevel'] = $level;
        if ($level !== null && ($best === null || $rank[$level] > $rank[$best])) {
            $best = $level;
        }
    }
    return ['giftLevel' => $best, 'giftCoinsTotal' => array_sum(array_column($posts, 'totalGiftCoins'))];
}
