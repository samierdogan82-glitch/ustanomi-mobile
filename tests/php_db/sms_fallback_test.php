<?php
declare(strict_types=1);
/**
 * Real DB test for the SMS fallback worker (includes/sms-fallback.php) with
 * a recording sender: no SMS is ever sent. Skips cleanly (exit 0) unless
 * DB_HOST is local.
 *
 * Run: php tests/php_db/sms_fallback_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS.
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/notifications.php';
require_once __DIR__ . '/../../includes/sms-fallback.php';
load_env_file();
$host = getenv('DB_HOST') ?: '';
if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
    echo "SKIPPED: no local DB_HOST configured (this is expected in CI).\n";
    exit(0);
}
$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}
$pdo = db();
$pdo->exec("DELETE FROM users WHERE email LIKE 'smsfb-test-%@test.local'");
$mk = static function (string $tag, string $phone, int $smsFallback = 1) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role, sms_fallback) VALUES (:e, :p, 'x', 'Sms Test', 'MASTER', :s)")
        ->execute([':e' => "smsfb-test-$tag@test.local", ':p' => $phone, ':s' => $smsFallback]);
    return (int)$pdo->lastInsertId();
};
$pro = $mk('pro', '+905321110001');
$optout = $mk('optout', '+905321110002', 0);
$cust = $mk('cust', '+905321110003');

$sent = [];
$fail = false;
$send = static function (string $phone, string $text) use (&$sent, &$fail): bool {
    $sent[] = [$phone, $text];
    return !$fail;
};
$state = static fn(int $id): string => (string)$pdo->query("SELECT sms_state FROM user_notifications WHERE id = $id")->fetchColumn();
$last = static fn(int $u): int => (int)$pdo->query("SELECT MAX(id) FROM user_notifications WHERE user_id = $u")->fetchColumn();
$age = static function (int $id, int $minutes) use ($pdo): void {
    $pdo->exec("UPDATE user_notifications SET created_at = CURRENT_TIMESTAMP - INTERVAL $minutes MINUTE WHERE id = $id");
};
$now = (int)$pdo->query('SELECT UNIX_TIMESTAMP()')->fetchColumn();

// --- Marking at notify time ---
notify_marketplace($pdo, [$pro], $cust, 'OFFER_ACCEPTED', ['leadTitle' => 'Mutfak', 'priceKurus' => 165000]);
$accepted = $last($pro);
check('money event is marked PENDING', $state($accepted) === 'PENDING');
notify_marketplace($pdo, [$pro], $cust, 'OFFER_REJECTED', ['leadTitle' => 'Banyo', 'leadId' => 4]);
check('non-eligible marketplace event stays NONE', $state($last($pro)) === 'NONE');
notify_user($pdo, $pro, 'NEW_FOLLOWER', 'Biri seni takip etti');
check('social notification stays NONE', $state($last($pro)) === 'NONE');

// --- Too early ---
$r = sms_fallback_run($pdo, $send, $now);
check('before the delay nothing is sent', $sent === [] && ($r['WAIT'] ?? 0) === 1 && $state($accepted) === 'PENDING');

// --- After the delay ---
$age($accepted, 11);
$r = sms_fallback_run($pdo, $send, $now);
check('after the delay one sms goes out', count($sent) === 1 && ($r['SENT'] ?? 0) === 1 && $state($accepted) === 'SENT');
check('to the right phone, title only', $sent[0][0] === '+905321110001' && $sent[0][1] === 'Ustanomi: Teklifin kabul edildi. Ayrinti uygulamada.');
sms_fallback_run($pdo, $send, $now);
check('a second run does not resend', count($sent) === 1);

// --- Read in time ---
notify_marketplace($pdo, [$cust], $pro, 'NEW_OFFER', ['leadTitle' => 'Mutfak', 'leadId' => 9, 'proName' => 'Usta']);
$offer = $last($cust);
$age($offer, 30);
$pdo->exec("UPDATE user_notifications SET is_read = 1 WHERE id = $offer");
sms_fallback_run($pdo, $send, $now);
check('read notification is skipped', count($sent) === 1 && $state($offer) === 'SKIPPED');

// --- Opt-out ---
notify_marketplace($pdo, [$optout], $cust, 'PAYOUT_SENT', ['priceKurus' => 88000]);
$po = $last($optout);
$age($po, 30);
sms_fallback_run($pdo, $send, $now);
check('opted-out user gets no sms', count($sent) === 1 && $state($po) === 'SKIPPED');

// --- Duplicate and daily quota ---
notify_marketplace($pdo, [$pro], $cust, 'OFFER_ACCEPTED', ['leadTitle' => 'Mutfak', 'priceKurus' => 165000]);
$dup = $last($pro);
$age($dup, 30);
sms_fallback_run($pdo, $send, $now);
check('same title and link within a day is not texted again', count($sent) === 1 && $state($dup) === 'SKIPPED');
foreach (['JOB_APPROVED', 'JOB_DISPUTED', 'JOB_RESOLVED'] as $i => $e) {
    notify_marketplace($pdo, [$pro], $cust, $e, ['jobTitle' => "Is $i", 'jobCode' => "JOB-$i", 'decision' => 'RELEASE']);
    $age($last($pro), 30);
}
$r = sms_fallback_run($pdo, $send, $now);
$proSent = (int)$pdo->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $pro AND sms_state = 'SENT'")->fetchColumn();
check('daily limit: 3 sms per user, the rest skipped (sent ' . $proSent . ')', $proSent === 3 && ($r['SKIP_QUOTA'] ?? 0) === 1);

// --- Provider failure: FAILED, never retried ---
notify_marketplace($pdo, [$cust], $pro, 'JOB_RESOLVED', ['jobTitle' => 'Is', 'decision' => 'REFUND']);
$f = $last($cust);
$age($f, 30);
$fail = true;
$before = count($sent);
sms_fallback_run($pdo, $send, $now);
check('provider failure marks FAILED', $state($f) === 'FAILED' && count($sent) === $before + 1);
$fail = false;
sms_fallback_run($pdo, $send, $now);
check('a failed sms is not retried', count($sent) === $before + 1);

// --- Dry run changes nothing ---
notify_marketplace($pdo, [$cust], $pro, 'PAYOUT_SENT', ['priceKurus' => 1000]);
$dry = $last($cust);
$age($dry, 30);
$r = sms_fallback_run($pdo, $send, $now, SMS_FALLBACK_DELAY_MINUTES, 50, false);
check('dry run reports SENT but leaves the row PENDING', ($r['SENT'] ?? 0) === 1 && $state($dry) === 'PENDING');

// --- Preference column default ---
check('new users default to sms fallback on', (int)$pdo->query("SELECT sms_fallback FROM users WHERE id = $pro")->fetchColumn() === 1);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
