<?php
declare(strict_types=1);

/**
 * Backfill posters for showcase videos that have none (needs ffmpeg).
 *
 *   php scripts/make-posters.php [--limit=200] [--dry-run]
 *
 * Safe to re-run (cron-friendly): only rows with video_filename set and
 * poster_filename NULL are touched; failures are left NULL for the next run.
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/video-upload.php';

$limit  = 200;
$dryRun = false;
foreach (array_slice($argv, 1) as $arg) {
    if (preg_match('/^--limit=(\d+)$/', $arg, $m) === 1) {
        $limit = max(1, min(5000, (int)$m[1]));
    } elseif ($arg === '--dry-run') {
        $dryRun = true;
    }
}

if (ffmpeg_binary() === null) {
    fwrite(STDERR, "ffmpeg not found: install it or set USTANOMI_FFMPEG in the env file.\n");
    exit(2);
}

$root      = dirname(__DIR__);
$videoDir  = $root . '/uploads/videos';
$posterDir = $root . '/uploads/posters';
if (!is_dir($posterDir) && !mkdir($posterDir, 0750, true) && !is_dir($posterDir)) {
    fwrite(STDERR, "cannot create $posterDir\n");
    exit(2);
}

$pdo  = db();
$stmt = $pdo->prepare(
    'SELECT id, video_filename FROM talent_posts
     WHERE video_filename IS NOT NULL AND poster_filename IS NULL
     ORDER BY id DESC LIMIT ' . $limit
);
$stmt->execute();
$rows = $stmt->fetchAll();
$upd  = $pdo->prepare('UPDATE talent_posts SET poster_filename = :poster WHERE id = :id AND poster_filename IS NULL');

$done = 0;
$failed = 0;
foreach ($rows as $row) {
    $video = $videoDir . '/' . (string)$row['video_filename'];
    if (showcase_video_url((string)$row['video_filename']) === null || !is_file($video)) {
        $failed++;
        echo "skip #{$row['id']}: video missing\n";
        continue;
    }
    $poster = bin2hex(random_bytes(16)) . '.jpg';
    if ($dryRun) {
        echo "would generate #{$row['id']} -> $poster\n";
        continue;
    }
    if (generate_video_poster($video, $posterDir . '/' . $poster)) {
        $upd->execute([':poster' => $poster, ':id' => (int)$row['id']]);
        $done++;
        echo "ok #{$row['id']} -> $poster\n";
    } else {
        $failed++;
        echo "fail #{$row['id']}\n";
    }
}

echo "posters: $done generated, $failed failed, " . count($rows) . " candidates\n";
exit($failed > 0 && $done === 0 && count($rows) > 0 ? 1 : 0);
