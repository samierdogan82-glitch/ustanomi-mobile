<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test for refresh tokens (api/session_refresh.php,
 * includes/auth-sessions.php). Skips cleanly (exit 0) unless DB_HOST is
 * local, so CI never breaks.
 *
 * Run: php tests/php_db/session_refresh_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/auth-sessions.php';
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
$baseUrl = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();

function call(string $jar, string $method, string $url, ?array $body = null): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_HTTPHEADER => ['Content-Type: application/json', 'User-Agent: Dart/3.14 (dart:io)'], CURLOPT_TIMEOUT => 10]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}

$pdo->exec("DELETE FROM users WHERE email LIKE 'rt-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket = 'session_refresh'");
$mk = static function (string $email) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550001111', 'x', 'RT Test', 'CUSTOMER')")->execute([':e' => $email]);
    return (int)$pdo->lastInsertId();
};
$uid = $mk('rt-test-a@test.local');
$jar = sys_get_temp_dir() . '/rt-test.jar';
@unlink($jar);
$url = "$baseUrl/api/session_refresh.php";
$active = static fn(int $u): int => (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE user_id = $u AND revoked_at IS NULL")->fetchColumn();

// --- Happy path: no PHP session -> refresh -> signed in ---
check('me.php without session is 401', call($jar, 'GET', "$baseUrl/api/me.php")['code'] === 401);
$t1 = auth_session_issue($pdo, $uid, 'test');
check('only the hash is stored', (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE token_hash = '" . hash('sha256', $t1) . "'")->fetchColumn() === 1
    && (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE token_hash = '$t1'")->fetchColumn() === 0);
$r = call($jar, 'POST', $url, ['refreshToken' => $t1]);
$t2 = (string)($r['body']['refreshToken'] ?? '');
check('refresh ok (200) with a new token', $r['code'] === 200 && auth_token_valid_format($t2) && $t2 !== $t1 && ($r['body']['userId'] ?? 0) === $uid);
check('session restored (me.php 200)', call($jar, 'GET', "$baseUrl/api/me.php")['code'] === 200);
check('device label stored', $pdo->query("SELECT device_label FROM auth_sessions WHERE token_hash = '" . hash('sha256', $t2) . "'")->fetchColumn() === 'Dart/3.14 (dart:io)');
check('expiry ~30 days ahead', (int)$pdo->query("SELECT TIMESTAMPDIFF(DAY, UTC_TIMESTAMP(), expires_at) FROM auth_sessions WHERE token_hash = '" . hash('sha256', $t2) . "'")->fetchColumn() >= 29);

// --- Parallel refresh with the old token right away: race, not theft ---
$race = call($jar, 'POST', $url, ['refreshToken' => $t1]);
check('old token right after rotation -> 409 REFRESH_RACE', $race['code'] === 409 && ($race['body']['errorCode'] ?? '') === 'REFRESH_RACE');
check('race does not revoke the new token', $active($uid) === 1);

// --- Reuse later: theft -> everything revoked ---
$pdo->exec("UPDATE auth_sessions SET revoked_at = UTC_TIMESTAMP() - INTERVAL 5 MINUTE WHERE token_hash = '" . hash('sha256', $t1) . "'");
$t3 = auth_session_issue($pdo, $uid, 'other device');
$reuse = call($jar, 'POST', $url, ['refreshToken' => $t1]);
check('reused token -> 401 SESSION_EXPIRED', $reuse['code'] === 401 && ($reuse['body']['errorCode'] ?? '') === 'SESSION_EXPIRED');
check('reuse revokes every session of the user', $active($uid) === 0);
check('new token no longer works after theft', call($jar, 'POST', $url, ['refreshToken' => $t2])['code'] === 401);
check('other device token revoked too', call($jar, 'POST', $url, ['refreshToken' => $t3])['code'] === 401);

// --- Expired / malformed ---
$t4 = auth_session_issue($pdo, $uid, 'x');
$pdo->exec("UPDATE auth_sessions SET expires_at = UTC_TIMESTAMP() - INTERVAL 1 SECOND WHERE token_hash = '" . hash('sha256', $t4) . "'");
check('expired token -> 401', call($jar, 'POST', $url, ['refreshToken' => $t4])['code'] === 401);
check('malformed token -> 401', call($jar, 'POST', $url, ['refreshToken' => 'abc'])['code'] === 401);
check('GET -> 405', call($jar, 'GET', $url)['code'] === 405);

// --- Suspended user ---
$t5 = auth_session_issue($pdo, $uid, 'x');
$pdo->exec("UPDATE users SET is_suspended = 1, suspended_reason = 'test' WHERE id = $uid");
$sus = call($jar, 'POST', $url, ['refreshToken' => $t5]);
check('suspended user -> 403 ACCOUNT_SUSPENDED', $sus['code'] === 403);
check('suspension revokes sessions', $active($uid) === 0);
$pdo->exec("UPDATE users SET is_suspended = 0, suspended_reason = NULL WHERE id = $uid");

// --- Logout revokes this device's token only ---
$jar2 = sys_get_temp_dir() . '/rt-test2.jar';
@unlink($jar2);
$a = auth_session_issue($pdo, $uid, 'phone');
$b = auth_session_issue($pdo, $uid, 'tablet');
$a2 = (string)(call($jar2, 'POST', $url, ['refreshToken' => $a])['body']['refreshToken'] ?? '');
$csrf = (string)(call($jar2, 'GET', "$baseUrl/api/csrf.php")['body']['data']['csrf_token'] ?? call($jar2, 'GET', "$baseUrl/api/csrf.php")['body']['csrf_token'] ?? '');
$ch = curl_init("$baseUrl/api/me.php");
curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_POST => true, CURLOPT_COOKIEJAR => $jar2, CURLOPT_COOKIEFILE => $jar2,
    CURLOPT_HTTPHEADER => ['Content-Type: application/json', 'X-CSRF-Token: ' . $csrf],
    CURLOPT_POSTFIELDS => json_encode(['action' => 'logout', 'refreshToken' => $a2, 'csrf_token' => $csrf])]);
$logoutCode = (int)(curl_exec($ch) !== false ? curl_getinfo($ch, CURLINFO_RESPONSE_CODE) : 0);
curl_close($ch);
check('logout ok', $logoutCode === 200);
check('logged-out token no longer refreshes', call($jar2, 'POST', $url, ['refreshToken' => $a2])['code'] === 401);
check('other device still refreshes', call($jar2, 'POST', $url, ['refreshToken' => $b])['code'] === 200);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
