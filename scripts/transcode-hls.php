<?php

declare(strict_types=1);

/**
 * Cron worker (every minute): converts queued showcase videos to HLS.
 * Does nothing unless USTANOMI_HLS=1 and ffmpeg is installed.
 *   * * * * * /usr/local/lsws/lsphp82/bin/php /home/ustanomi.com/public_html/scripts/transcode-hls.php >> /home/ustanomi.com/backups/transcode-hls.log 2>&1
 *   php scripts/transcode-hls.php --dry-run     (lists what would be converted)
 *   php scripts/transcode-hls.php --limit=10    (posts per run, default 3)
 *   php scripts/transcode-hls.php --backfill=200     (queue up to 200 older videos, newest first; converts nothing)
 *   php scripts/transcode-hls.php --retry-failed=50  (give failed posts three more attempts; converts nothing)
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/video-hls.php';
load_env_file();

if (!hls_enabled()) {
    exit(0); // silent: the cron line may be installed before the feature is switched on
}
$dryRun = in_array('--dry-run', $argv, true);
$limit = 3;
foreach (array_slice($argv, 1) as $arg) {
    if (preg_match('/^--limit=(\d+)$/', $arg, $m) === 1) {
        $limit = max(1, min(50, (int)$m[1]));
    }
}
// Queue commands: they only mark posts; the regular cron run converts them.
foreach (array_slice($argv, 1) as $arg) {
    if (preg_match('/^--(backfill|retry-failed)(?:=(\d+))?$/', $arg, $m) === 1) {
        $n = isset($m[2]) ? (int)$m[2] : 100;
        $queued = $m[1] === 'backfill' ? hls_queue_backfill(db(), $n) : hls_requeue_failed(db(), $n);
        echo gmdate('Y-m-d H:i:s') . ' ' . $m[1] . ': ' . $queued . ' queued' . PHP_EOL;
        exit(0);
    }
}
if (!$dryRun && ffmpeg_binary() === null) {
    fwrite(STDERR, gmdate('Y-m-d H:i:s') . " ffmpeg not found; nothing converted\n");
    exit(1);
}
// One run at a time: conversions are CPU-heavy and a run may outlast a minute.
$lock = fopen(sys_get_temp_dir() . '/ustanomi-transcode-hls.lock', 'c');
if ($lock === false || !flock($lock, LOCK_EX | LOCK_NB)) {
    exit(0);
}

$pdo = db();
$videoDir = dirname(__DIR__) . '/uploads/videos';
$hlsRoot  = dirname(__DIR__) . '/uploads/hls';
$posts = hls_pending_posts($pdo, $limit);
if ($dryRun) {
    foreach ($posts as $p) {
        echo 'would convert post ' . $p['id'] . ' (' . $p['video_filename'] . ')' . PHP_EOL;
    }
    echo count($posts) . ' queued (dry run, nothing converted)' . PHP_EOL;
    exit(0);
}
$counts = [];
foreach ($posts as $p) {
    $result = hls_transcode_post($pdo, $p, $videoDir, $hlsRoot);
    $counts[$result] = ($counts[$result] ?? 0) + 1;
}
if ($counts !== []) {
    echo gmdate('Y-m-d H:i:s') . ' ' . json_encode($counts) . PHP_EOL;
}
