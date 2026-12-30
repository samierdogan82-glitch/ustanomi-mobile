<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: api/admin/auth.php login lockout threshold (4th = unlocked,
 * 5th = locked, locked attempts do not extend locked_until, expired lock resets
 * counter to 1 and clears locked_until).
 *
 * Fail-closed isolation: runs ONLY against an isolated synthetic gate DB
 * (DB_NAME starting with ustanomi_test or ustanomi_e2e on loopback DB_HOST)
 * and a loopback T1_BASE_URL. Never touches pre-existing rows; creates a
 * random unique test account and deletes only that row in finally.
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/admin-security.php';
load_env_file();

$host        = (string)(getenv('DB_HOST') ?: '');
$gateContext = (string)(getenv('USTANOMI_GATE_CONTEXT') ?: '');
$gateToken   = (string)(getenv('USTANOMI_GATE_TOKEN') ?: '');
$gatePid     = (int)(getenv('USTANOMI_GATE_PID') ?: 0);
$base        = (string)(getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099');
$baseHost    = (string)(parse_url($base, PHP_URL_HOST) ?: '');
$basePort    = (int)(parse_url($base, PHP_URL_PORT) ?: 80);
$isLoopbackDb   = in_array($host, ['127.0.0.1', 'localhost', '::1'], true);
$isLoopbackHttp = in_array($baseHost, ['127.0.0.1', 'localhost', '::1'], true);

if ($gateContext !== '1' && $gateToken === '') {
    echo "SKIPPED: not in isolated gate context.\n";
    exit(0);
}
if ($gateToken === '' || $gatePid <= 0 || !$isLoopbackDb || !$isLoopbackHttp || $basePort <= 0) {
    fwrite(STDERR, "FAIL GATE_ISOLATION: missing USTANOMI_GATE_TOKEN/USTANOMI_GATE_PID or non-loopback target.\n");
    exit(1);
}

$pdo = db();
try {
    $dbToken = (string)($pdo->query('SELECT token FROM _iso_gate_identity LIMIT 1')->fetchColumn() ?: '');
} catch (Throwable $e) {
    fwrite(STDERR, "FAIL GATE_ISOLATION: DB is not an isolated gate database (_iso_gate_identity missing).\n");
    exit(1);
}
if ($dbToken === '' || !hash_equals($gateToken, $dbToken)) {
    fwrite(STDERR, "FAIL GATE_ISOLATION: DB gate token mismatch.\n");
    exit(1);
}

// Prove the TCP listener on $basePort is owned by this gate's temporary PHP PID BEFORE any HTTP request.
$listenerPid = 0;
if (DIRECTORY_SEPARATOR === '\\') {
    $netstatOut = [];
    @exec('netstat -ano -p TCP', $netstatOut);
    foreach ($netstatOut as $line) {
        if (preg_match('/^\s*TCP\s+(?:127\.0\.0\.1|0\.0\.0\.0|\[::1\]|\[::\]):' . $basePort . '\s+\S+\s+LISTENING\s+(\d+)\s*$/i', $line, $m)) {
            $listenerPid = (int)$m[1];
            break;
        }
    }
}
if ($listenerPid !== $gatePid) {
    fwrite(STDERR, "FAIL GATE_ISOLATION: listener on port $basePort is PID $listenerPid, expected gate PID $gatePid.\n");
    exit(1);
}

$chId = curl_init(rtrim($base, '/') . '/api/_iso_gate_identity.php');
curl_setopt_array($chId, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 5]);
$idRaw  = (string)curl_exec($chId);
$idCode = (int)curl_getinfo($chId, CURLINFO_RESPONSE_CODE);
curl_close($chId);
$idJson = json_decode($idRaw, true);
$httpToken = is_array($idJson) ? (string)($idJson['gateToken'] ?? '') : '';
$httpPid   = is_array($idJson) ? (int)($idJson['pid'] ?? 0) : 0;
if ($idCode !== 200 || $httpToken === '' || !hash_equals($gateToken, $httpToken) || $httpPid !== $gatePid) {
    fwrite(STDERR, "FAIL GATE_ISOLATION: HTTP target mismatch (HTTP $idCode, pid=$httpPid vs $gatePid).\n");
    exit(1);
}

$failures = 0;
function check(string $name, bool $ok, string $detail = ''): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($detail !== '' ? " ($detail)" : '') . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

function post_login(string $jar, string $url, array $body): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_POST           => true,
        CURLOPT_COOKIEJAR      => $jar,
        CURLOPT_COOKIEFILE     => $jar,
        CURLOPT_HTTPHEADER     => ['Content-Type: application/json'],
        CURLOPT_POSTFIELDS     => json_encode($body),
        CURLOPT_TIMEOUT        => 10,
    ]);
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}

$pdo = db();
$email = 'lock-test-' . bin2hex(random_bytes(8)) . '@test.local';
$secret = random_bytes(20);
$password = 'LockTest#' . bin2hex(random_bytes(8));

$pdo->prepare(
    "INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active)
     VALUES (:e, :h, 'Lock Test', 'FINANCE', :s, 1, 1)"
)->execute([
    ':e' => $email,
    ':h' => password_hash($password, PASSWORD_DEFAULT),
    ':s' => admin_encrypt_totp_secret($secret),
]);
$insertedId = (int)$pdo->lastInsertId();

$jar = tempnam(sys_get_temp_dir(), 'admlock');
$loginUrl = rtrim($base, '/') . '/api/admin/auth.php?action=login';
$sel = $pdo->prepare('SELECT failed_login_count, locked_until FROM admin_users WHERE id = :id');
$target = admin_login_target($email);
$clearRate = $pdo->prepare("DELETE FROM admin_audit_log WHERE action = 'ADMIN_LOGIN_FAILED' AND target_id = :tgt");

try {
    // Attempts 1..4 with wrong password must NOT lock.
    for ($i = 1; $i <= 4; $i++) {
        $res = post_login($jar, $loginUrl, ['email' => $email, 'password' => 'wrong-pass-' . $i]);
        check("attempt_{$i}_returns_401", $res['code'] === 401, "HTTP {$res['code']}");
    }
    $sel->execute([':id' => $insertedId]);
    $r4 = $sel->fetch();
    check('4th_attempt_not_locked', (int)$r4['failed_login_count'] === 4 && $r4['locked_until'] === null, json_encode($r4));

    // Attempt 5 with wrong password MUST lock.
    $res5 = post_login($jar, $loginUrl, ['email' => $email, 'password' => 'wrong-pass-5']);
    $sel->execute([':id' => $insertedId]);
    $r5 = $sel->fetch();
    check('5th_attempt_locks', $res5['code'] === 401 && (int)$r5['failed_login_count'] === 5 && $r5['locked_until'] !== null, json_encode($r5));

    // Clear this test target's rate-limit log rows so subsequent requests reach auth.php lock logic instead of 429.
    $clearRate->execute([':tgt' => $target]);

    // Attempt 6 while locked (even with right password) must NOT increment or extend locked_until.
    $res6 = post_login($jar, $loginUrl, ['email' => $email, 'password' => $password]);
    $sel->execute([':id' => $insertedId]);
    $r6 = $sel->fetch();
    check(
        'locked_attempt_does_not_extend',
        $res6['code'] === 401 && (int)$r6['failed_login_count'] === 5 && $r6['locked_until'] === $r5['locked_until'],
        json_encode($r6)
    );

    // Expired lock: one wrong attempt must reset count to 1 and clear locked_until.
    $clearRate->execute([':tgt' => $target]);
    $pdo->prepare('UPDATE admin_users SET locked_until = DATE_SUB(NOW(), INTERVAL 1 MINUTE) WHERE id = :id')
        ->execute([':id' => $insertedId]);
    $resExp = post_login($jar, $loginUrl, ['email' => $email, 'password' => 'wrong-after-expire']);
    $sel->execute([':id' => $insertedId]);
    $re = $sel->fetch();
    check(
        'expired_lock_resets_to_1',
        $resExp['code'] === 401 && (int)$re['failed_login_count'] === 1 && $re['locked_until'] === null,
        json_encode($re)
    );

    // Right password succeeds once lock expired.
    $clearRate->execute([':tgt' => $target]);
    $resOk = post_login($jar, $loginUrl, ['email' => $email, 'password' => $password]);
    check('valid_login_after_expire_succeeds', $resOk['code'] === 200 && !empty($resOk['body']['success']), "HTTP {$resOk['code']}");
} finally {
    $clearRate->execute([':tgt' => $target]);
    if ($insertedId > 0) {
        $pdo->prepare('DELETE FROM admin_users WHERE id = :id AND email = :e')->execute([':id' => $insertedId, ':e' => $email]);
    }
    @unlink($jar);
}

exit($failures === 0 ? 0 : 1);
