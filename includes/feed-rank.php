<?php

declare(strict_types=1);

/**
 * "Senin için" quality score (talent_posts.rank_score). No personal data:
 * the same number for every viewer. Replaces the old trending_score order,
 * which only counted likes and never decayed.
 *
 *   score = 1000 * rate * volume * recency * author * reports * explore
 *
 * Switched on with USTANOMI_FEED_RANK=1 (after the migration is applied).
 * The pure functions are tested in tests/php/feed_rank_test.php.
 */

require_once __DIR__ . '/feed-watch.php';

// What an action is worth. A quote request is the marketplace's goal, so it
// outweighs everything a viewer can do by just watching.
const FEED_RANK_W_LIKE    = 1.0;
const FEED_RANK_W_COMMENT = 2.0;
const FEED_RANK_W_SAVE    = 3.0;
const FEED_RANK_W_REQUEST = 5.0;

// A post with few views is pulled toward an average rate instead of jumping
// to the top (or bottom) on its first handful of viewers.
const FEED_RANK_PRIOR_VIEWS = 50.0;
const FEED_RANK_PRIOR_RATE  = 0.08;
// Likes need no counted view, so a ring of accounts could push the rate past
// anything real viewers produce. Nothing above this counts.
const FEED_RANK_RATE_CAP    = 0.6;

const FEED_RANK_HALF_LIFE_HOURS = 72.0;
// The part of the score that never decays, so good old work stays findable.
const FEED_RANK_EVERGREEN       = 0.25;

// New posts get shown before they have numbers of their own.
const FEED_RANK_EXPLORE_VIEWS = 30;
const FEED_RANK_EXPLORE_HOURS = 48.0;
const FEED_RANK_EXPLORE_BOOST = 1.5;

// Finished videos: the share of watches that reached the end, pulled toward
// the prior so a post with two watches is not judged on them. The factor is
// 1.0 at the prior and moves the score by at most about +/-20%.
const FEED_RANK_COMPLETION_PRIOR         = 0.3;
const FEED_RANK_COMPLETION_PRIOR_WATCHES = 10.0;
const FEED_RANK_COMPLETION_GAIN          = 0.3;

/** Seconds after which the lazy refresh recomputes (no cron needed). */
const FEED_RANK_STALE_SECONDS = 600;

function feed_rank_enabled(): bool
{
    return getenv('USTANOMI_FEED_RANK') === '1';
}

/**
 * Weighted actions per view, smoothed toward the prior and capped.
 *
 * @param array{likes?: int, comments?: int, saves?: int, requests?: int, views?: int} $p
 */
function feed_rank_engagement_rate(array $p): float
{
    $likes    = max(0, (int)($p['likes'] ?? 0));
    $comments = max(0, (int)($p['comments'] ?? 0));
    $saves    = max(0, (int)($p['saves'] ?? 0));
    $requests = max(0, (int)($p['requests'] ?? 0));
    $weighted = $likes * FEED_RANK_W_LIKE + $comments * FEED_RANK_W_COMMENT
        + $saves * FEED_RANK_W_SAVE + $requests * FEED_RANK_W_REQUEST;
    // Never fewer views than people who acted: actions without a counted
    // view must not look like a 100% hit rate.
    $views = max((int)($p['views'] ?? 0), $likes + $comments + $saves + $requests);
    $rate  = ($weighted + FEED_RANK_PRIOR_RATE * FEED_RANK_PRIOR_VIEWS) / ($views + FEED_RANK_PRIOR_VIEWS);
    return min($rate, FEED_RANK_RATE_CAP);
}

/** 1.0 for a new post, falling toward FEED_RANK_EVERGREEN. */
function feed_rank_recency(float $ageHours): float
{
    $ageHours = max(0.0, $ageHours);
    return FEED_RANK_EVERGREEN + (1 - FEED_RANK_EVERGREEN) * (0.5 ** ($ageHours / FEED_RANK_HALF_LIFE_HOURS));
}

/** Verified pros and well-rated pros rank a little higher; 1.0 otherwise. */
function feed_rank_author(bool $verified, float $ratingAvg, int $ratingCount): float
{
    $factor = 1.0 + ($verified ? 0.15 : 0.0);
    // Three reviews before a rating moves anything; 3.0 is neutral, 5.0 is +20%.
    if ($ratingCount >= 3) {
        $factor += 0.2 * max(0.0, min(1.0, ($ratingAvg - 3.0) / 2.0));
    }
    return $factor;
}

/** 1.0 with no watch data; above it when more viewers finish the video than usual. */
function feed_rank_completion(int $watches, int $completions): float
{
    $watches = max(0, $watches);
    $completions = max(0, min($completions, $watches));
    $rate = ($completions + FEED_RANK_COMPLETION_PRIOR * FEED_RANK_COMPLETION_PRIOR_WATCHES)
        / ($watches + FEED_RANK_COMPLETION_PRIOR_WATCHES);
    return 1.0 + FEED_RANK_COMPLETION_GAIN * ($rate - FEED_RANK_COMPLETION_PRIOR);
}

/**
 * @param array{likes?: int, comments?: int, saves?: int, requests?: int, views?: int, watches?: int, completions?: int,
 *              age_seconds?: int, verified?: bool, rating_avg?: float, rating_count?: int,
 *              open_reports?: int} $p
 */
function feed_rank_score(array $p): float
{
    $ageHours = max(0, (int)($p['age_seconds'] ?? 0)) / 3600;
    $views    = max(0, (int)($p['views'] ?? 0));
    $weighted = max(0, (int)($p['likes'] ?? 0)) * FEED_RANK_W_LIKE
        + max(0, (int)($p['comments'] ?? 0)) * FEED_RANK_W_COMMENT
        + max(0, (int)($p['saves'] ?? 0)) * FEED_RANK_W_SAVE
        + max(0, (int)($p['requests'] ?? 0)) * FEED_RANK_W_REQUEST;

    $score = 1000.0
        * feed_rank_engagement_rate($p)
        // More total engagement helps, but only gently (log), so one viral
        // post does not bury everything else.
        * (1.0 + log(1.0 + $weighted) / 5.0)
        * feed_rank_recency($ageHours)
        * feed_rank_completion((int)($p['watches'] ?? 0), (int)($p['completions'] ?? 0))
        * feed_rank_author((bool)($p['verified'] ?? false), (float)($p['rating_avg'] ?? 0), (int)($p['rating_count'] ?? 0))
        // Open reports push a post down until a moderator has looked at it.
        / (1.0 + 0.5 * max(0, (int)($p['open_reports'] ?? 0)));

    if ($views < FEED_RANK_EXPLORE_VIEWS && $ageHours < FEED_RANK_EXPLORE_HOURS) {
        $score *= FEED_RANK_EXPLORE_BOOST;
    }
    return round($score, 4);
}

/**
 * Recomputes rank_score for up to $limit visible posts, never-scored and
 * longest-waiting first. Returns how many rows were scored. With $write
 * false nothing is stored and the scored rows are returned instead.
 *
 * @return int|list<array{id: int, score: float}>
 */
function feed_rank_recompute(PDO $pdo, int $limit = 2000, bool $write = true): int|array
{
    $limit = max(1, min(20000, $limit));
    // Watch columns arrive with a later migration; without them the factor is neutral.
    $watch = feed_watch_available($pdo) ? 'p.watch_count, p.completions_count,' : '0 AS watch_count, 0 AS completions_count,';
    $rows = $pdo->query(
        'SELECT p.id, p.likes_count, p.comments_count, p.views_count, p.work_requests_count, ' . $watch . '
                TIMESTAMPDIFF(SECOND, p.created_at, NOW()) AS age_seconds,
                (SELECT COUNT(*) FROM talent_saves s WHERE s.talent_post_id = p.id) AS saves,
                (SELECT COUNT(*) FROM moderation_reports r
                  WHERE r.target_type = "TALENT_POST" AND r.target_id = p.id AND r.status = "OPEN") AS open_reports,
                u.is_verified_master, COALESCE(sp.rating_avg, 0) AS rating_avg, COALESCE(sp.rating_count, 0) AS rating_count
         FROM talent_posts p
         JOIN users u ON u.id = p.author_user_id
         LEFT JOIN pro_social_profiles sp ON sp.user_id = p.author_user_id
         WHERE p.moderation_state = "VISIBLE"
         ORDER BY p.rank_updated_at IS NOT NULL, p.rank_updated_at ASC, p.id ASC
         LIMIT ' . $limit
    )->fetchAll(PDO::FETCH_ASSOC);

    $scored = [];
    foreach ($rows as $r) {
        $scored[] = ['id' => (int)$r['id'], 'score' => feed_rank_score([
            'likes'        => (int)$r['likes_count'],
            'comments'     => (int)$r['comments_count'],
            'saves'        => (int)$r['saves'],
            'requests'     => (int)$r['work_requests_count'],
            'views'        => (int)$r['views_count'],
            'watches'      => (int)$r['watch_count'],
            'completions'  => (int)$r['completions_count'],
            'age_seconds'  => (int)$r['age_seconds'],
            'verified'     => (int)$r['is_verified_master'] === 1,
            'rating_avg'   => (float)$r['rating_avg'],
            'rating_count' => (int)$r['rating_count'],
            'open_reports' => (int)$r['open_reports'],
        ])];
    }
    if (!$write) {
        return $scored;
    }
    $upd = $pdo->prepare('UPDATE talent_posts SET rank_score = :s, rank_updated_at = NOW() WHERE id = :id');
    foreach ($scored as $row) {
        $upd->execute([':s' => $row['score'], ':id' => $row['id']]);
    }
    return count($scored);
}

/**
 * Called from the feed request: recomputes when the scores are older than
 * FEED_RANK_STALE_SECONDS or a visible post has none yet. One request at a
 * time does the work (MySQL named lock, no waiting); the rest serve what is
 * there. Never throws: a ranking hiccup must not take the feed down.
 */
function feed_rank_refresh_if_stale(PDO $pdo, int $limit = 500): bool
{
    try {
        $row = $pdo->query(
            'SELECT TIMESTAMPDIFF(SECOND, MAX(rank_updated_at), NOW()) AS age,
                    EXISTS (SELECT 1 FROM talent_posts
                             WHERE rank_updated_at IS NULL AND moderation_state = "VISIBLE") AS unscored
             FROM talent_posts'
        )->fetch(PDO::FETCH_ASSOC);
        $age = $row['age'] ?? null;
        $stale = $age === null ? (int)($row['unscored'] ?? 0) === 1
            : ((int)$age >= FEED_RANK_STALE_SECONDS || (int)($row['unscored'] ?? 0) === 1);
        if (!$stale) {
            return false;
        }
        if ((int)$pdo->query('SELECT GET_LOCK("ustanomi_feed_rank", 0)')->fetchColumn() !== 1) {
            return false; // another request is already recomputing
        }
        try {
            feed_rank_recompute($pdo, $limit);
        } finally {
            $pdo->query('SELECT RELEASE_LOCK("ustanomi_feed_rank")');
        }
        return true;
    } catch (Throwable $e) {
        error_log('feed_rank_refresh_if_stale: ' . get_debug_type($e));
        return false;
    }
}
