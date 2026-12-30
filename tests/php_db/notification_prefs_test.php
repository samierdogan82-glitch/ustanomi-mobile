<?php
declare(strict_types=1);

/**
 * Notification preferences over HTTP against the local server (T1_BASE_URL,
 * default http://127.0.0.1:8099), signed in with the store-review phone:
 *  - GET notifications.php?action=prefs lists the muted types (none at first);
 *  - set_prefs stores only the types a user may mute and rejects others;
 *  - notify_user() skips a muted type but still delivers SYSTEM / money events.
 * The review user's preferences and the test notifications are reset after.
 *
 * Run: php tests/php_db/notification_prefs_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/consent.php';
require_once __DIR__ . '/../../includes/notifications.php';

load_env_file();
$phone = trim(explode(',', (string)getenv('USTANOMI_REVIEW_PHONES'))[0]);
$code = (string)getenv('USTANOMI_REVIEW_OTP');
if (!in_array(getenv('DB_HOST') ?: '', ['127.0.0.1', 'localhost', '::1'], true) || $phone === '' || $code === '') {
    echo "SKIPPED: needs a local DB and USTANOMI_REVIEW_PHONES/USTANOMI_REVIEW_OTP (expected in CI).\n";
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

function httpJson(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_CUSTOMREQUEST => $method, CURLOPT_HTTPHEADER => array_merge(['Content-Type: application/json'], $headers),
        CURLOPT_TIMEOUT => 10,
    ]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
    }
    $raw = curl_exec($ch);
    $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    $json = is_string($raw) ? json_decode($raw, true) : null;
    return ['status' => $status, 'body' => is_array($json) ? $json : ['_raw' => $raw]];
}

// Pure helpers first (no server needed).
check('parse ignores unknown and duplicate types',
    notif_muted_parse('NEW_FOLLOWER,BOGUS,NEW_FOLLOWER,SYSTEM') === ['NEW_FOLLOWER']);
check('parse of null is empty', notif_muted_parse(null) === []);

$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('send_otp', 'verify_otp') AND subject LIKE 'ip:127.0.0.1%'");
$jarDir = sys_get_temp_dir() . '/notif-prefs-cookies';
@mkdir($jarDir, 0777, true);
$jar = $jarDir . '/me.jar';
@unlink($jar);

$csrf = (string)(httpJson($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '');
$h = ['X-CSRF-Token: ' . $csrf];
httpJson($jar, 'POST', "$base/api/send_otp.php", ['phone' => $phone, 'purpose' => 'login'], $h);
$login = httpJson($jar, 'POST', "$base/api/verify_otp.php",
    ['phone' => $phone, 'otp' => $code, 'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION], $h);
$me = (int)($login['body']['userId'] ?? 0);
check('signed in', $me > 0);
// Signing in starts a new session, so the token fetched before it is no longer valid.
$h = ['X-CSRF-Token: ' . (string)(httpJson($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')];

$cleanup = static function () use ($pdo, $me): void {
    if ($me > 0) {
        $pdo->exec("UPDATE users SET notif_muted = NULL WHERE id = $me");
        $pdo->exec("DELETE FROM user_notifications WHERE user_id = $me AND title LIKE 'NOTIFPREFS%'");
    }
};

try {
    $cleanup();
    $p = httpJson($jar, 'GET', "$base/api/notifications.php?action=prefs");
    check('prefs: nothing muted at first', ($p['body']['muted'] ?? null) === []);
    check('prefs: lists the mutable types', ($p['body']['mutable'] ?? null) === USTANOMI_NOTIF_MUTABLE);

    $bad = httpJson($jar, 'POST', "$base/api/notifications.php", ['action' => 'set_prefs', 'muted' => ['SYSTEM']], $h);
    check('set_prefs rejects a type that cannot be muted', $bad['status'] === 400);

    $ok = httpJson($jar, 'POST', "$base/api/notifications.php",
        ['action' => 'set_prefs', 'muted' => ['NEW_FOLLOWER', 'NEW_COMMENT']], $h);
    check('set_prefs stores the muted types', $ok['status'] === 200
        && ($ok['body']['muted'] ?? null) === ['NEW_COMMENT', 'NEW_FOLLOWER']);
    $p = httpJson($jar, 'GET', "$base/api/notifications.php?action=prefs");
    check('prefs reads them back', ($p['body']['muted'] ?? null) === ['NEW_COMMENT', 'NEW_FOLLOWER']);

    notify_user($pdo, $me, 'NEW_FOLLOWER', 'NOTIFPREFS follower');
    notify_user($pdo, $me, 'SYSTEM', 'NOTIFPREFS system');
    notify_user($pdo, $me, 'NEW_MESSAGE', 'NOTIFPREFS message');
    $titles = $pdo->query("SELECT title FROM user_notifications WHERE user_id = $me AND title LIKE 'NOTIFPREFS%' ORDER BY id")
        ->fetchAll(PDO::FETCH_COLUMN);
    check('muted type is not delivered', !in_array('NOTIFPREFS follower', $titles, true));
    check('SYSTEM is always delivered', in_array('NOTIFPREFS system', $titles, true));
    check('unmuted type is delivered', in_array('NOTIFPREFS message', $titles, true));

    $clear = httpJson($jar, 'POST', "$base/api/notifications.php", ['action' => 'set_prefs', 'muted' => []], $h);
    check('set_prefs with an empty list unmutes all', ($clear['body']['muted'] ?? null) === []);
} finally {
    $cleanup();
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
