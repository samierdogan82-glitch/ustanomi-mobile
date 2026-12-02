<?php
declare(strict_types=1);

/**
 * Phone sign-in without a service request (purpose=login): send_otp.php takes
 * no job title and verify_otp.php signs in without opening a lead. The quote
 * flow (a title, no purpose) still requires the title and still opens a lead.
 * Real HTTP against the local server (T1_BASE_URL, default
 * http://127.0.0.1:8099) with the store-review phone from USTANOMI_REVIEW_PHONES;
 * the review code is read from the env and never printed. Skips cleanly
 * without a local MySQL / review phone.
 *
 * Run: php tests/php_db/otp_login_only_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/consent.php';

load_env_file();
$host = getenv('DB_HOST') ?: '';
$phone = trim(explode(',', (string)getenv('USTANOMI_REVIEW_PHONES'))[0]);
$code = (string)getenv('USTANOMI_REVIEW_OTP');
if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true) || $phone === '' || $code === '') {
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

$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
// sys_get_temp_dir() is the short (ASCII) path on Windows; tempnam() would
// return the long one, which cURL cannot write a cookie jar to.
$jarDir = sys_get_temp_dir() . '/otp-login-only-cookies';
@mkdir($jarDir, 0777, true);
$pdo = db();
$leadsOf = static function (int $userId) use ($pdo): int {
    $s = $pdo->prepare('SELECT COUNT(*) FROM leads WHERE owner_customer_id = :u');
    $s->execute([':u' => $userId]);
    return (int)$s->fetchColumn();
};
$consent = ['ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION];
// Re-runs from the same IP would hit the 5-per-5-minutes OTP limit; the local
// test database's localhost counters are reset (never anything else).
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('send_otp', 'verify_otp') AND subject LIKE 'ip:127.0.0.1%'");

// 1) login-only: no title needed, no lead created
$jar = $jarDir . '/login.jar';
@unlink($jar);
$csrf = (string)(httpJson($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '');
$h = ['X-CSRF-Token: ' . $csrf];
$send = httpJson($jar, 'POST', "$base/api/send_otp.php", ['phone' => $phone, 'purpose' => 'login'], $h);
check('purpose=login: send_otp accepts a missing job title (got ' . $send['status'] . ')', $send['status'] === 200 && ($send['body']['status'] ?? '') === 'ok');

$existing = $pdo->prepare('SELECT id FROM users WHERE phone = :p AND is_active = 1 ORDER BY id LIMIT 1');
$existing->execute([':p' => $phone]);
$knownId = (int)($existing->fetchColumn() ?: 0);
$before = $knownId > 0 ? $leadsOf($knownId) : 0;

$verify = httpJson($jar, 'POST', "$base/api/verify_otp.php", ['phone' => $phone, 'otp' => $code] + $consent, $h);
$userId = (int)($verify['body']['userId'] ?? 0);
check('purpose=login: verify signs in', $verify['status'] === 200 && ($verify['body']['verified'] ?? false) === true && $userId > 0);
check('purpose=login: no lead id returned', $userId > 0 && (int)($verify['body']['leadId'] ?? -1) === 0 && ($verify['body']['lead'] ?? null) === null);
check('purpose=login: a 30-day refresh token is issued', preg_match('/^[0-9a-f]{64}$/', (string)($verify['body']['refreshToken'] ?? '')) === 1);
check('purpose=login: no lead row created', $userId > 0 && $leadsOf($userId) === ($knownId === $userId ? $before : 0));
$me = httpJson($jar, 'GET', "$base/api/me.php");
check('purpose=login: session is live (me.php)', $userId > 0 && (int)($me['body']['user']['id'] ?? 0) === $userId);
@unlink($jar);

// 2) quote flow unchanged: title still required without purpose=login ...
$jar = $jarDir . '/quote.jar';
@unlink($jar);
$csrf = (string)(httpJson($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '');
$h = ['X-CSRF-Token: ' . $csrf];
$noTitle = httpJson($jar, 'POST', "$base/api/send_otp.php", ['phone' => $phone], $h);
check('quote flow: missing title still refused (400, got ' . $noTitle['status'] . ')', $noTitle['status'] === 400);

// ... and a title still opens a lead
$before = $leadsOf($userId);
httpJson($jar, 'POST', "$base/api/send_otp.php", ['phone' => $phone, 'serviceTitle' => 'Giriş testi talebi'], $h);
$quote = httpJson($jar, 'POST', "$base/api/verify_otp.php", ['phone' => $phone, 'otp' => $code] + $consent, $h);
check('quote flow: verify returns a lead id', (int)($quote['body']['leadId'] ?? 0) > 0);
check('quote flow: one lead row created', $leadsOf($userId) === $before + 1);
@unlink($jar);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
