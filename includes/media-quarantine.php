<?php
declare(strict_types=1);

/**
 * When content is deleted its files must stop being reachable at their old
 * public /uploads/... URLs. They are moved (not destroyed) to
 * uploads/_removed/<same path>, which the web never serves (.htaccess,
 * dev router), so moderation/legal holds still have them.
 */

const USTANOMI_REMOVED_DIR = '_removed';

/** Moves uploads/<rel> to uploads/_removed/<rel>; unknown shapes and missing files are skipped. */
function quarantine_uploads(array $relPaths, ?string $uploadsRoot = null): int
{
    $root = $uploadsRoot ?? dirname(__DIR__) . '/uploads';
    $moved = 0;
    foreach ($relPaths as $rel) {
        $hls = is_string($rel) && preg_match('#^hls/[a-f0-9]{32}$#D', $rel);
        if (!$hls && (!is_string($rel) || !preg_match('#^[a-z_]+/[a-f0-9]{32}\.[a-z0-9]{2,4}$#D', $rel))) {
            continue;
        }
        $from = $root . '/' . $rel;
        if (is_link($from) || is_link(dirname($from)) || ($hls ? !is_dir($from) : !is_file($from))) {
            continue;
        }
        $to = $root . '/' . USTANOMI_REMOVED_DIR . '/' . $rel;
        if (!is_dir(dirname($to)) && !@mkdir(dirname($to), 0750, true) && !is_dir(dirname($to))) {
            continue;
        }
        if (!file_exists($to) && !is_link(dirname($to)) && @rename($from, $to)) {
            // Stamp quarantine time so S-4 retention measures 30 days from removal, not original upload (SD-5).
            $now = time();
            @touch($to, $now);
            if ($hls && is_dir($to)) {
                foreach (@scandir($to) ?: [] as $entry) {
                    if ($entry === '.' || $entry === '..') {
                        continue;
                    }
                    $child = $to . '/' . $entry;
                    if (!is_link($child) && is_file($child)) {
                        @touch($child, $now);
                    }
                }
            }
            $moved++;
        }
    }
    return $moved;
}

/** Upload paths of one post: video, poster, photos. @return list<string> */
function post_media_paths(PDO $pdo, int $postId): array
{
    $q = $pdo->prepare('SELECT video_filename, poster_filename, hls_dir FROM talent_posts WHERE id = :id');
    $q->execute([':id' => $postId]);
    $row = $q->fetch() ?: [];
    $out = [];
    if (preg_match('/^[a-f0-9]{32}$/D', (string)($row['hls_dir'] ?? ''))) {
        $out[] = 'hls/' . $row['hls_dir'];
    }
    if (!empty($row['video_filename'])) {
        $out[] = 'videos/' . $row['video_filename'];
    }
    if (!empty($row['poster_filename'])) {
        $out[] = 'posters/' . $row['poster_filename'];
    }
    $p = $pdo->prepare('SELECT filename FROM talent_post_photos WHERE talent_post_id = :id');
    $p->execute([':id' => $postId]);
    foreach ($p->fetchAll(PDO::FETCH_COLUMN) as $f) {
        $out[] = 'photos/' . $f;
    }
    return $out;
}

/** Upload path of one story (public or close-friends folder). */
function story_media_path(PDO $pdo, int $storyId): ?string
{
    $q = $pdo->prepare('SELECT media_filename, audience FROM pro_stories WHERE id = :id');
    $q->execute([':id' => $storyId]);
    $row = $q->fetch();
    if (!$row || empty($row['media_filename'])) {
        return null;
    }
    return ($row['audience'] === 'CLOSE_FRIENDS' ? 'stories_private' : 'stories') . '/' . $row['media_filename'];
}
