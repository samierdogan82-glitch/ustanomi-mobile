<?php

declare(strict_types=1);

/**
 * Watch time: how long a viewer kept a post on screen. One row per viewer
 * per post per day keeps the longest watch (talent_post_watches); the post
 * carries the totals (watch_count, watch_ms_total, completions_count).
 * A finished video is a stronger signal than a counted view, so it feeds
 * the quality score and the viewer's interests.
 *
 * The pure functions are tested in tests/php/feed_watch_test.php.
 */

/** Shorter than this is a swipe past, not a watch. */
const FEED_WATCH_MIN_MS = 1000;
/** Nothing above ten minutes is believed (a phone left on the table). */
const FEED_WATCH_MAX_MS = 600000;
/** Share of the video that counts as "watched to the end". */
const FEED_WATCH_COMPLETE_SHARE = 0.9;
/** Photos and videos of unknown length: this long on screen counts as complete. */
const FEED_WATCH_FALLBACK_COMPLETE_MS = 5000;

/** Milliseconds the client reported, bounded; null when it is not a watch. */
function feed_watch_clamp(mixed $ms): ?int
{
    if (is_string($ms) && preg_match('/^\d{1,9}$/', $ms) === 1) {
        $ms = (int)$ms;
    }
    if (!is_int($ms) || $ms < FEED_WATCH_MIN_MS) {
        return null;
    }
    return min($ms, FEED_WATCH_MAX_MS);
}

/** The server decides from its own record of the video's length. */
function feed_watch_completed(int $watchedMs, ?int $durationMs, bool $isPhoto): bool
{
    if ($isPhoto || $durationMs === null || $durationMs <= 0) {
        return $watchedMs >= FEED_WATCH_FALLBACK_COMPLETE_MS;
    }
    return $watchedMs >= (int)ceil($durationMs * FEED_WATCH_COMPLETE_SHARE);
}

/** True once the watch-time migration is applied (asked once per request). */
function feed_watch_available(PDO $pdo): bool
{
    static $known = null;
    if ($known === null) {
        try {
            $known = $pdo->query("SHOW COLUMNS FROM talent_posts LIKE 'watch_count'")->fetch() !== false;
        } catch (Throwable $e) {
            $known = false;
        }
    }
    return $known;
}

/**
 * Stores a watch. The longest watch of the day wins, so re-watching or a
 * second report never counts twice; own posts and hidden posts are ignored.
 *
 * @return array{stored: bool, completed: bool}
 */
function feed_watch_record(PDO $pdo, int $postId, string $viewerKey, int $viewerId, int $watchedMs): array
{
    $none = ['stored' => false, 'completed' => false];
    $post = $pdo->prepare(
        'SELECT video_duration_ms, media_type FROM talent_posts
         WHERE id = :id AND moderation_state = "VISIBLE" AND author_user_id <> :self'
    );
    $post->execute([':id' => $postId, ':self' => $viewerId]);
    $p = $post->fetch(PDO::FETCH_ASSOC);
    if ($p === false) {
        return $none;
    }
    $completed = feed_watch_completed(
        $watchedMs,
        $p['video_duration_ms'] !== null ? (int)$p['video_duration_ms'] : null,
        (string)$p['media_type'] === 'PHOTO'
    );

    $pdo->beginTransaction();
    try {
        $old = $pdo->prepare(
            'SELECT watched_ms, completed FROM talent_post_watches
             WHERE talent_post_id = :id AND viewer_key = :k AND watch_date = UTC_DATE() FOR UPDATE'
        );
        $old->execute([':id' => $postId, ':k' => $viewerKey]);
        $row = $old->fetch(PDO::FETCH_ASSOC);
        if ($row === false) {
            $pdo->prepare(
                'INSERT INTO talent_post_watches (talent_post_id, viewer_key, watch_date, viewer_user_id, watched_ms, completed)
                 VALUES (:id, :k, UTC_DATE(), :u, :ms, :c)'
            )->execute([':id' => $postId, ':k' => $viewerKey, ':u' => $viewerId > 0 ? $viewerId : null, ':ms' => $watchedMs, ':c' => $completed ? 1 : 0]);
            $addCount = 1;
            $addMs = $watchedMs;
            $addDone = $completed ? 1 : 0;
        } elseif ($watchedMs > (int)$row['watched_ms']) {
            $pdo->prepare(
                'UPDATE talent_post_watches SET watched_ms = :ms, completed = :c
                 WHERE talent_post_id = :id AND viewer_key = :k AND watch_date = UTC_DATE()'
            )->execute([':ms' => $watchedMs, ':c' => ($completed || (int)$row['completed'] === 1) ? 1 : 0, ':id' => $postId, ':k' => $viewerKey]);
            $addCount = 0;
            $addMs = $watchedMs - (int)$row['watched_ms'];
            $addDone = $completed && (int)$row['completed'] === 0 ? 1 : 0;
        } else {
            $pdo->commit();
            return ['stored' => false, 'completed' => (int)$row['completed'] === 1];
        }
        $pdo->prepare(
            'UPDATE talent_posts SET watch_count = watch_count + :n, watch_ms_total = watch_ms_total + :ms,
                    completions_count = completions_count + :d WHERE id = :id'
        )->execute([':n' => $addCount, ':ms' => $addMs, ':d' => $addDone, ':id' => $postId]);
        $pdo->commit();
    } catch (Throwable $e) {
        $pdo->rollBack();
        throw $e;
    }
    return ['stored' => true, 'completed' => $completed];
}
