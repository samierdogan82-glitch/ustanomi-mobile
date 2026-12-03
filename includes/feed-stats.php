<?php

declare(strict_types=1);

/**
 * Numbers for the admin "Akış & Algoritma" page: what the feed produced per
 * day (views, finished watches, likes, saves, follows, profile visits, quote
 * requests) and the same per 1,000 views, so a ranking change can be judged
 * by what it brought in rather than by feel.
 *
 * The pure functions are tested in tests/php/feed_stats_test.php.
 */

require_once __DIR__ . '/feed-rank.php';
require_once __DIR__ . '/feed-affinity.php';
require_once __DIR__ . '/video-hls.php';

const FEED_STATS_DAYS = 14;
const FEED_STATS_METRICS = ['views', 'watches', 'completions', 'likes', 'saves', 'comments', 'follows',
    'profile_views', 'requests', 'not_interested'];

/** Events per 1,000 views; null when there were no views to divide by. */
function feed_stats_per_thousand(int $events, int $views): ?float
{
    return $views > 0 ? round($events * 1000 / $views, 1) : null;
}

/** Share of watches that reached the end, in percent; null without watches. */
function feed_stats_completion_pct(int $completions, int $watches): ?float
{
    return $watches > 0 ? round(min($completions, $watches) * 100 / $watches, 1) : null;
}

/**
 * One row per day, newest first, with every metric present (0 when nothing
 * happened) and the derived rates.
 *
 * @param array<string, array<string, int>> $byMetric metric => ['Y-m-d' => count]
 * @return list<array<string, mixed>>
 */
function feed_stats_days(array $byMetric, string $today, int $days = FEED_STATS_DAYS): array
{
    $out = [];
    $base = strtotime($today . ' 00:00:00 UTC');
    for ($i = 0; $i < $days; $i++) {
        $date = gmdate('Y-m-d', $base - $i * 86400);
        $row = ['date' => $date];
        foreach (FEED_STATS_METRICS as $m) {
            $row[$m] = max(0, (int)($byMetric[$m][$date] ?? 0));
        }
        $row['profile_views_per_1000'] = feed_stats_per_thousand($row['profile_views'], $row['views']);
        $row['requests_per_1000']      = feed_stats_per_thousand($row['requests'], $row['views']);
        $row['completion_pct']         = feed_stats_completion_pct($row['completions'], $row['watches']);
        $out[] = $row;
    }
    return $out;
}

/** Adds one to today's counter. Never throws: a counter must not break a page. */
function feed_counter_bump(PDO $pdo, string $metric): void
{
    if (preg_match('/^[a-z_]{1,40}$/', $metric) !== 1) {
        return;
    }
    try {
        $pdo->prepare(
            'INSERT INTO feed_daily_counters (stat_date, metric, count) VALUES (UTC_DATE(), :m, 1)
             ON DUPLICATE KEY UPDATE count = count + 1'
        )->execute([':m' => $metric]);
    } catch (Throwable $e) {
        // Table arrives with a migration; until then there is nothing to count into.
    }
}

/**
 * Daily counts straight from the tables. A table that does not exist yet
 * (migration not applied) simply contributes zeros.
 *
 * @return array<string, array<string, int>>
 */
function feed_stats_collect(PDO $pdo, int $days = FEED_STATS_DAYS): array
{
    $days = max(1, min(90, $days));
    $since = "DATE_SUB(UTC_DATE(), INTERVAL $days DAY)";
    $queries = [
        'views'          => "SELECT view_date AS d, COUNT(*) AS n FROM talent_post_views WHERE view_date >= $since GROUP BY view_date",
        'watches'        => "SELECT watch_date AS d, COUNT(*) AS n FROM talent_post_watches WHERE watch_date >= $since GROUP BY watch_date",
        'completions'    => "SELECT watch_date AS d, COUNT(*) AS n FROM talent_post_watches WHERE watch_date >= $since AND completed = 1 GROUP BY watch_date",
        'likes'          => "SELECT DATE(created_at) AS d, COUNT(*) AS n FROM talent_likes WHERE created_at >= $since GROUP BY DATE(created_at)",
        'saves'          => "SELECT DATE(created_at) AS d, COUNT(*) AS n FROM talent_saves WHERE created_at >= $since GROUP BY DATE(created_at)",
        'comments'       => "SELECT DATE(created_at) AS d, COUNT(*) AS n FROM talent_comments WHERE created_at >= $since AND moderation_state = 'VISIBLE' GROUP BY DATE(created_at)",
        'follows'        => "SELECT DATE(created_at) AS d, COUNT(*) AS n FROM pro_follows WHERE created_at >= $since GROUP BY DATE(created_at)",
        'requests'       => "SELECT DATE(created_at) AS d, COUNT(*) AS n FROM leads WHERE created_at >= $since
                              AND (source_talent_post_id IS NOT NULL OR target_pro_user_id IS NOT NULL) GROUP BY DATE(created_at)",
        'not_interested' => "SELECT DATE(created_at) AS d, COUNT(*) AS n FROM post_not_interested WHERE created_at >= $since GROUP BY DATE(created_at)",
        'profile_views'  => "SELECT stat_date AS d, count AS n FROM feed_daily_counters WHERE metric = 'profile_views' AND stat_date >= $since",
    ];
    $out = [];
    foreach ($queries as $metric => $sql) {
        $out[$metric] = [];
        try {
            foreach ($pdo->query($sql)->fetchAll(PDO::FETCH_ASSOC) as $r) {
                $out[$metric][(string)$r['d']] = (int)$r['n'];
            }
        } catch (Throwable $e) {
            // Missing table: zeros.
        }
    }
    return $out;
}

/**
 * State of the ranking itself.
 *
 * @return array<string, mixed>
 */
function feed_stats_summary(PDO $pdo): array
{
    $one = static function (string $sql) use ($pdo): mixed {
        try {
            return $pdo->query($sql)->fetchColumn();
        } catch (Throwable $e) {
            return null;
        }
    };
    $int = static fn(mixed $v): ?int => $v === null || $v === false ? null : (int)$v;
    return [
        'rankEnabled'      => feed_rank_enabled(),
        'personalEnabled'  => feed_personal_enabled(),
        'visiblePosts'     => $int($one('SELECT COUNT(*) FROM talent_posts WHERE moderation_state = "VISIBLE"')),
        'scoredPosts'      => $int($one('SELECT COUNT(*) FROM talent_posts WHERE moderation_state = "VISIBLE" AND rank_updated_at IS NOT NULL')),
        'lastScoredAt'     => ($v = $one('SELECT MAX(rank_updated_at) FROM talent_posts')) ? (string)$v : null,
        'viewersProfiled'  => $int($one('SELECT COUNT(*) FROM user_feed_profiles')),
        'personalOff'      => $int($one('SELECT COUNT(*) FROM users WHERE feed_personal = 0')),
        'hls'              => hls_state_counts($pdo),
    ];
}

/**
 * The posts the ranking currently puts first, with the numbers behind them.
 *
 * @return list<array<string, mixed>>
 */
function feed_stats_top_posts(PDO $pdo, int $limit = 10): array
{
    $limit = max(1, min(50, $limit));
    $watch = feed_watch_available($pdo) ? 'p.watch_count, p.completions_count' : '0 AS watch_count, 0 AS completions_count';
    try {
        $rows = $pdo->query(
            "SELECT p.id, p.skill_title, p.pro_handle, p.cluster_code, p.rank_score, p.views_count, p.likes_count,
                    p.comments_count, p.work_requests_count, $watch, p.created_at
             FROM talent_posts p
             WHERE p.moderation_state = 'VISIBLE'
             ORDER BY p.rank_score DESC, p.id DESC LIMIT $limit"
        )->fetchAll(PDO::FETCH_ASSOC);
    } catch (Throwable $e) {
        return []; // rank_score arrives with a migration
    }
    $out = [];
    foreach ($rows as $r) {
        $out[] = [
            'id'            => (int)$r['id'],
            'title'         => (string)$r['skill_title'],
            'handle'        => '@' . ltrim((string)$r['pro_handle'], '@'),
            'cluster'       => (string)$r['cluster_code'],
            'score'         => round((float)$r['rank_score'], 1),
            'views'         => (int)$r['views_count'],
            'likes'         => (int)$r['likes_count'],
            'comments'      => (int)$r['comments_count'],
            'requests'      => (int)$r['work_requests_count'],
            'completionPct' => feed_stats_completion_pct((int)$r['completions_count'], (int)$r['watch_count']),
            'createdAt'     => (string)$r['created_at'],
        ];
    }
    return $out;
}
