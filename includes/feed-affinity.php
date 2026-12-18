<?php

declare(strict_types=1);

/**
 * What a signed-in viewer is interested in, for the personal part of the
 * "Senin için" order: a 0..1 affinity per profession cluster and a home
 * city. Built from what the viewer did in the last 30 days and cached in
 * user_cluster_affinity / user_feed_profiles (refreshed when older than
 * FEED_AFFINITY_STALE_SECONDS). Used only when USTANOMI_FEED_PERSONAL=1.
 *
 * The pure functions are tested in tests/php/feed_affinity_test.php.
 */

require_once __DIR__ . '/feed-watch.php';

// What an action says about interest in a cluster.
const FEED_AFFINITY_W_VIEW    = 0.2;
// Watching a post to the end, on top of the view itself.
const FEED_AFFINITY_W_FINISHED = 0.6;
const FEED_AFFINITY_W_LIKE    = 1.0;
const FEED_AFFINITY_W_COMMENT = 1.5;
const FEED_AFFINITY_W_SAVE    = 2.0;
const FEED_AFFINITY_W_FOLLOW  = 3.0;
const FEED_AFFINITY_W_REQUEST = 5.0;
// "İlgilenmiyorum" on a post counts against its cluster.
const FEED_AFFINITY_W_NOT_INTERESTED = 3.0;

const FEED_AFFINITY_WINDOW_DAYS    = 30;
const FEED_AFFINITY_HALF_LIFE_DAYS = 14.0;
const FEED_AFFINITY_MAX_CLUSTERS   = 8;
/** Below this share of the top cluster an interest is noise, not a taste. */
const FEED_AFFINITY_MIN_SCORE      = 0.02;
const FEED_AFFINITY_STALE_SECONDS  = 1800;

// How much each personal fact moves a post (see feed_personal_multiplier).
const FEED_PERSONAL_AFFINITY_GAIN = 0.6;
const FEED_PERSONAL_CITY_BOOST    = 1.25;
const FEED_PERSONAL_FOLLOW_BOOST  = 1.15;
const FEED_PERSONAL_SEEN_FACTOR   = 0.35;

/** Personal ranking needs the quality score underneath it. */
function feed_personal_enabled(): bool
{
    return getenv('USTANOMI_FEED_RANK') === '1' && getenv('USTANOMI_FEED_PERSONAL') === '1';
}

/** 1.0 today, 0.5 after one half-life. */
function feed_affinity_decay(float $ageDays): float
{
    return 0.5 ** (max(0.0, $ageDays) / FEED_AFFINITY_HALF_LIFE_DAYS);
}

/**
 * Sums decayed weights per cluster and scales the strongest to 1.0.
 *
 * @param iterable<array{cluster: string, weight: float, age_days: float}> $events
 * @return array<string, float> strongest first, at most FEED_AFFINITY_MAX_CLUSTERS
 */
function feed_affinity_from_events(iterable $events): array
{
    $raw = [];
    foreach ($events as $e) {
        $cluster = trim((string)($e['cluster'] ?? ''));
        $weight  = (float)($e['weight'] ?? 0);
        if ($cluster === '' || $weight == 0.0) {
            continue;
        }
        // Negative weights ("İlgilenmiyorum") pull a cluster down.
        $raw[$cluster] = ($raw[$cluster] ?? 0.0) + $weight * feed_affinity_decay((float)($e['age_days'] ?? 0));
    }
    $raw = array_filter($raw, static fn(float $sum): bool => $sum > 0);
    if ($raw === []) {
        return [];
    }
    arsort($raw);
    $top = reset($raw);
    $out = [];
    foreach ($raw as $cluster => $sum) {
        $score = round($sum / $top, 4);
        if ($score < FEED_AFFINITY_MIN_SCORE || count($out) >= FEED_AFFINITY_MAX_CLUSTERS) {
            break;
        }
        $out[$cluster] = $score;
    }
    return $out;
}

/** City names compare without case or stray spaces ("İstanbul " = "istanbul"). */
function feed_city_key(?string $city): string
{
    $city = trim((string)$city);
    return $city === '' ? '' : mb_strtolower(str_replace(['İ', 'I'], ['i', 'ı'], $city), 'UTF-8');
}

/**
 * How a viewer's interests move one post. Multiplies the quality score:
 * 1.0 changes nothing.
 */
function feed_personal_multiplier(float $affinity, bool $sameCity, bool $followed, bool $seen): float
{
    $affinity = max(0.0, min(1.0, $affinity));
    return (1.0 + FEED_PERSONAL_AFFINITY_GAIN * $affinity)
        * ($sameCity ? FEED_PERSONAL_CITY_BOOST : 1.0)
        * ($followed ? FEED_PERSONAL_FOLLOW_BOOST : 1.0)
        * ($seen ? FEED_PERSONAL_SEEN_FACTOR : 1.0);
}

/**
 * Reads the last 30 days of the viewer's actions. Their own posts never
 * count. A quote request counts for the cluster of the post or the pro it
 * was sent from; open requests with neither carry no cluster.
 *
 * @return array{clusters: array<string, float>, city: ?string}
 */
function feed_affinity_compute(PDO $pdo, int $userId): array
{
    $days = FEED_AFFINITY_WINDOW_DAYS;
    $age  = static fn(string $col): string => "TIMESTAMPDIFF(HOUR, $col, NOW()) / 24";
    // Finished watches arrive with a later migration (includes/feed-watch.php).
    $finished = feed_watch_available($pdo)
        ? 'UNION ALL
         SELECT p.cluster_code, ' . FEED_AFFINITY_W_FINISHED . ', ' . $age('w.created_at') . "
           FROM talent_post_watches w JOIN talent_posts p ON p.id = w.talent_post_id
          WHERE w.viewer_user_id = :u8 AND w.completed = 1
            AND w.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY) AND p.author_user_id <> :s8"
        : '';
    $stmt = $pdo->prepare(
        'SELECT p.cluster_code AS cluster, ' . FEED_AFFINITY_W_VIEW . ' AS weight, ' . $age('v.created_at') . " AS age_days
           FROM talent_post_views v JOIN talent_posts p ON p.id = v.talent_post_id
          WHERE v.viewer_user_id = :u1 AND v.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY) AND p.author_user_id <> :s1
         UNION ALL
         SELECT p.cluster_code, " . FEED_AFFINITY_W_LIKE . ', ' . $age('l.created_at') . "
           FROM talent_likes l JOIN talent_posts p ON p.id = l.talent_post_id
          WHERE l.user_id = :u2 AND l.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY) AND p.author_user_id <> :s2
         UNION ALL
         SELECT p.cluster_code, " . FEED_AFFINITY_W_SAVE . ', ' . $age('s.created_at') . "
           FROM talent_saves s JOIN talent_posts p ON p.id = s.talent_post_id
          WHERE s.user_id = :u3 AND s.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY) AND p.author_user_id <> :s3
         UNION ALL
         SELECT p.cluster_code, " . FEED_AFFINITY_W_COMMENT . ', ' . $age('c.created_at') . "
           FROM talent_comments c JOIN talent_posts p ON p.id = c.talent_post_id
          WHERE c.user_id = :u4 AND c.moderation_state = 'VISIBLE'
            AND c.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY) AND p.author_user_id <> :s4
         UNION ALL
         SELECT sp.cluster_code, " . FEED_AFFINITY_W_FOLLOW . ', ' . $age('f.created_at') . "
           FROM pro_follows f JOIN pro_social_profiles sp ON sp.user_id = f.target_user_id
          WHERE f.follower_user_id = :u5 AND f.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY)
         UNION ALL
         SELECT COALESCE(p.cluster_code, sp.cluster_code), " . FEED_AFFINITY_W_REQUEST . ', ' . $age('ld.created_at') . "
           FROM leads ld
           LEFT JOIN talent_posts p ON p.id = ld.source_talent_post_id
           LEFT JOIN pro_social_profiles sp ON sp.user_id = ld.target_pro_user_id
          WHERE ld.owner_customer_id = :u6 AND ld.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY)
            AND COALESCE(p.cluster_code, sp.cluster_code) IS NOT NULL
         UNION ALL
         SELECT p.cluster_code, -" . FEED_AFFINITY_W_NOT_INTERESTED . ', ' . $age('ni.created_at') . "
           FROM post_not_interested ni JOIN talent_posts p ON p.id = ni.talent_post_id
          WHERE ni.user_id = :u7 AND ni.created_at >= DATE_SUB(NOW(), INTERVAL $days DAY)
         " . $finished
    );
    $stmt->execute(($finished !== '' ? [':u8' => $userId, ':s8' => $userId] : []) + [':u1' => $userId, ':s1' => $userId, ':u2' => $userId, ':s2' => $userId, ':u3' => $userId, ':s3' => $userId,
        ':u4' => $userId, ':s4' => $userId, ':u5' => $userId, ':u6' => $userId, ':u7' => $userId]);
    $events = [];
    foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) {
        $events[] = ['cluster' => (string)$r['cluster'], 'weight' => (float)$r['weight'], 'age_days' => (float)$r['age_days']];
    }

    // Home city: where the viewer last asked for work; a pro's own city otherwise.
    $city = $pdo->prepare(
        'SELECT city FROM (
             (SELECT city, 1 AS pri, created_at FROM leads WHERE owner_customer_id = :u1 ORDER BY created_at DESC, id DESC LIMIT 1)
             UNION ALL
             (SELECT city, 2 AS pri, updated_at FROM pro_social_profiles WHERE user_id = :u2 LIMIT 1)
         ) t ORDER BY pri LIMIT 1'
    );
    $city->execute([':u1' => $userId, ':u2' => $userId]);
    $home = $city->fetchColumn();

    return ['clusters' => feed_affinity_from_events($events), 'city' => is_string($home) && trim($home) !== '' ? trim($home) : null];
}

/**
 * False when the viewer switched personalisation off (users.feed_personal).
 * Any failure answers false: no profiling when in doubt.
 */
function feed_personal_opted_in(PDO $pdo, int $userId): bool
{
    if ($userId <= 0) {
        return false;
    }
    try {
        $s = $pdo->prepare('SELECT feed_personal FROM users WHERE id = :u');
        $s->execute([':u' => $userId]);
        return (int)$s->fetchColumn() === 1;
    } catch (Throwable $e) {
        error_log('feed_personal_opted_in: ' . get_debug_type($e));
        return false;
    }
}

/** Removes everything derived about the viewer (opt-out). */
function feed_affinity_forget(PDO $pdo, int $userId): void
{
    $pdo->prepare('DELETE FROM user_cluster_affinity WHERE user_id = :u')->execute([':u' => $userId]);
    $pdo->prepare('DELETE FROM user_feed_profiles WHERE user_id = :u')->execute([':u' => $userId]);
}

/** SQL condition hiding posts the viewer marked "İlgilenmiyorum" (viewer bound to $param). */
function feed_not_interested_filter_sql(string $param): string
{
    if (!preg_match('/^:[a-z_]+$/', $param)) {
        throw new InvalidArgumentException('Invalid placeholder.');
    }
    return 'NOT EXISTS (SELECT 1 FROM post_not_interested ni
                        WHERE ni.user_id = ' . $param . ' AND ni.talent_post_id = talent_posts.id)';
}

/** @param array{clusters: array<string, float>, city: ?string} $profile */
function feed_affinity_store(PDO $pdo, int $userId, array $profile): void
{
    $pdo->beginTransaction();
    try {
        $pdo->prepare('DELETE FROM user_cluster_affinity WHERE user_id = :u')->execute([':u' => $userId]);
        $ins = $pdo->prepare('INSERT INTO user_cluster_affinity (user_id, cluster_code, score) VALUES (:u, :c, :s)');
        foreach ($profile['clusters'] as $cluster => $score) {
            $ins->execute([':u' => $userId, ':c' => $cluster, ':s' => $score]);
        }
        $pdo->prepare(
            'INSERT INTO user_feed_profiles (user_id, home_city, computed_at) VALUES (:u, :c, NOW())
             ON DUPLICATE KEY UPDATE home_city = VALUES(home_city), computed_at = VALUES(computed_at)'
        )->execute([':u' => $userId, ':c' => $profile['city']]);
        $pdo->commit();
    } catch (Throwable $e) {
        $pdo->rollBack();
        throw $e;
    }
}

/**
 * The viewer's cached interests, recomputed when missing or stale. Guests
 * and any failure give an empty profile: the feed then shows the plain
 * quality order instead of breaking.
 *
 * @return array{clusters: array<string, float>, city: ?string}
 */
function feed_affinity_for_viewer(PDO $pdo, int $userId): array
{
    $empty = ['clusters' => [], 'city' => null];
    if ($userId <= 0) {
        return $empty;
    }
    try {
        $row = $pdo->prepare('SELECT home_city, TIMESTAMPDIFF(SECOND, computed_at, NOW()) AS age FROM user_feed_profiles WHERE user_id = :u');
        $row->execute([':u' => $userId]);
        $cached = $row->fetch(PDO::FETCH_ASSOC);
        if ($cached === false || (int)$cached['age'] >= FEED_AFFINITY_STALE_SECONDS) {
            $profile = feed_affinity_compute($pdo, $userId);
            feed_affinity_store($pdo, $userId, $profile);
            return $profile;
        }
        $stmt = $pdo->prepare('SELECT cluster_code, score FROM user_cluster_affinity WHERE user_id = :u ORDER BY score DESC');
        $stmt->execute([':u' => $userId]);
        $clusters = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) {
            $clusters[(string)$r['cluster_code']] = (float)$r['score'];
        }
        return ['clusters' => $clusters, 'city' => $cached['home_city'] !== null ? (string)$cached['home_city'] : null];
    } catch (Throwable $e) {
        error_log('feed_affinity_for_viewer: ' . get_debug_type($e));
        return $empty;
    }
}
