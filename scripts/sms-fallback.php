<?php

declare(strict_types=1);

/**
 * Cron worker (every minute): sends the SMS fallback for unread money / job
 * notifications. Does nothing unless USTANOMI_SMS_FALLBACK=1.
 *   * * * * * /usr/local/lsws/lsphp82/bin/php /home/ustanomi.com/public_html/scripts/sms-fallback.php >> /home/ustanomi.com/backups/sms-fallback.log 2>&1
 *   php scripts/sms-fallback.php --dry-run   (decides and prints, sends and marks nothing)
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/sms-fallback.php';
require_once __DIR__ . '/../includes/sms/sender_factory.php';
load_env_file();

if (!sms_fallback_enabled()) {
    exit(0); // silent: the cron line may be installed before the feature is switched on
}
$dryRun = in_array('--dry-run', $argv, true);
$lock = fopen(sys_get_temp_dir() . '/ustanomi-sms-fallback.lock', 'c');
if ($lock === false || !flock($lock, LOCK_EX | LOCK_NB)) {
    exit(0); // previous run still going
}

$pdo = db();
$sender = sms_sender_from_env();
$send = static function (string $phone, string $text) use ($sender, $dryRun): bool {
    if ($dryRun) {
        echo 'would send to ' . substr($phone, 0, 6) . '*****' . substr($phone, -2) . ': ' . $text . PHP_EOL;
        return true;
    }
    return $sender->send($phone, $text)->ok;
};
$result = sms_fallback_run($pdo, $send, time(), SMS_FALLBACK_DELAY_MINUTES, 50, !$dryRun);
if ($result !== []) {
    echo gmdate('Y-m-d H:i:s') . ' ' . json_encode($result) . ($dryRun ? ' (dry run)' : '') . PHP_EOL;
}
