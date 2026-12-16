<?php
declare(strict_types=1);

/**
 * Cron (every minute): sends queued push notifications through FCM.
 *   * * * * * php /path/scripts/push-worker.php >> /path/logs/push.log 2>&1
 * Runs batches for up to ~50 s; a second copy started meanwhile exits at once.
 * Needs USTANOMI_FCM_SERVICE_ACCOUNT (path to the service account JSON,
 * outside the web root). Without it nothing is sent and the queue waits.
 *   php scripts/push-worker.php [--once] [--prune]
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/push.php';
load_env_file();
validate_runtime_environment();

$lock = fopen(sys_get_temp_dir() . '/ustanomi-push-worker.lock', 'c');
if ($lock === false || !flock($lock, LOCK_EX | LOCK_NB)) {
    exit(0); // the previous run is still going
}

$sa = fcm_service_account();
if ($sa === null) {
    fwrite(STDERR, "push worker: USTANOMI_FCM_SERVICE_ACCOUNT missing or unreadable, nothing sent\n");
    exit(0);
}

$pdo = db();
$http = 'push_curl_http';
$token = null;
$tokenAt = 0;
$accessToken = static function () use ($sa, $http, &$token, &$tokenAt): string {
    // Google tokens live an hour; refresh well before that.
    if ($token === null || time() - $tokenAt > 1800) {
        $token = fcm_access_token($sa, $http, time());
        $tokenAt = time();
    }
    return $token;
};

$started = time();
$once = in_array('--once', $argv, true);
$total = ['sent' => 0, 'retried' => 0, 'dead' => 0, 'expired' => 0, 'dropped_tokens' => 0];
do {
    try {
        $s = push_process_batch($pdo, $sa['project_id'], $accessToken, $http, time());
    } catch (Throwable $e) {
        fwrite(STDERR, 'push worker: ' . $e->getMessage() . "\n");
        break;
    }
    foreach ($total as $k => $_) {
        $total[$k] += $s[$k];
    }
    $busy = ($s['sent'] + $s['retried'] + $s['dead']) > 0;
    if ($s['stopped'] || $once) {
        break;
    }
    if (!$busy) {
        sleep(5);
    }
} while (time() - $started < 50);

if (in_array('--prune', $argv, true)) {
    $total['pruned'] = push_prune($pdo, time());
}
if (array_sum($total) > 0) {
    echo gmdate('c') . ' ' . json_encode($total) . "\n";
}
