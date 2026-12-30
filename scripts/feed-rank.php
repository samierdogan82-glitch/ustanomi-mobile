<?php

declare(strict_types=1);

/**
 * Cron worker (every 10 minutes): recomputes the "Senin için" quality score.
 * Does nothing unless USTANOMI_FEED_RANK=1. Without the cron line the feed
 * request refreshes stale scores itself, so this is an optimisation.
 *   0,10,20,30,40,50 * * * * /usr/local/lsws/lsphp82/bin/php /home/ustanomi.com/public_html/scripts/feed-rank.php >> /home/ustanomi.com/backups/feed-rank.log 2>&1
 *   php scripts/feed-rank.php --dry-run   (prints the top 20, stores nothing)
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/feed-rank.php';
load_env_file();

$dryRun = in_array('--dry-run', $argv, true);
if (!feed_rank_enabled() && !$dryRun) {
    exit(0); // silent: the cron line may be installed before the feature is switched on
}
$pdo = db();
if ($dryRun) {
    $rows = feed_rank_recompute($pdo, 20000, false);
    usort($rows, static fn(array $a, array $b): int => $b['score'] <=> $a['score']);
    foreach (array_slice($rows, 0, 20) as $r) {
        echo str_pad((string)$r['id'], 8) . number_format($r['score'], 2, '.', '') . PHP_EOL;
    }
    echo count($rows) . ' posts scored (dry run, nothing stored)' . PHP_EOL;
    exit(0);
}
if ((int)$pdo->query('SELECT GET_LOCK("ustanomi_feed_rank", 0)')->fetchColumn() !== 1) {
    exit(0); // a feed request or a previous run is recomputing
}
$n = feed_rank_recompute($pdo, 20000);
$pdo->query('SELECT RELEASE_LOCK("ustanomi_feed_rank")');
echo gmdate('Y-m-d H:i:s') . ' scored ' . $n . PHP_EOL;
