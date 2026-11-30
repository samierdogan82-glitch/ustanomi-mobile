<?php
declare(strict_types=1);

/**
 * G9 — real DB+HTTP test: admin dashboard "Ustaya Aktarılan" and
 * "Platform Geliri" KPIs must reflect real payout decisions
 * (docs/ILERLEME.md G9). Before the fix, api/admin/dashboard.php:22-23
 * read ledger_transactions.escrow_status = 'USTAYA_AKTARILDI', a value
 * no code path ever writes — these KPIs were permanently 0 no matter how
 * many payouts were approved. The fix reads payout_batches (status
 * APPROVED/PAID), the table admin/finance.php actually writes to.
 *
 * Needs a local MySQL test database; skips cleanly (exit 0) if one
 * isn't configured, so this never breaks CI.
 *
 * Run: php tests/php_db/g9_dashboard_payout_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS (ustanomi.env or
 * USTANOMI_ENV_FILE), ADMIN_TOTP_KEY, T1_BASE_URL (default
 * http://127.0.0.1:8099).
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/admin-security.php';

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
    curl_close($ch);
    $json = is_string($raw) ? json_decode($raw, true) : null;
    return is_array($json) ? $json : ['_raw' => $raw];
}

function adminLogin(string $jar, string $baseUrl, array $admin): array
{
    $r1 = httpJson($jar, 'POST', "$baseUrl/api/admin/auth.php", ['action' => 'login', 'email' => $admin['email'], 'password' => $admin['password']]);
    if (($r1['next'] ?? '') !== 'TOTP') {
        return ['ok' => false, 'step' => 'login', 'body' => $r1];
    }
    $code = admin_totp_code($admin['secret'], time());
    $r2 = httpJson($jar, 'POST', "$baseUrl/api/admin/auth.php", ['action' => 'totp', 'code' => $code]);
    return ['ok' => ($r2['success'] ?? false) === true, 'body' => $r2];
}

// ---------------------------------------------------------------------
// Fixture: a fresh SUPER_ADMIN plus 2 payout_batches rows — one APPROVED
// (must count), one PENDING_APPROVAL (must NOT count).
// ---------------------------------------------------------------------
$pdo->exec("DELETE FROM payout_batches WHERE batch_code LIKE 'G9-TEST-%'");
$pdo->exec("DELETE FROM admin_users WHERE email IN ('g9-super@test.local', 'g9-super-b@test.local')");

$secret = random_bytes(20);
$password = bin2hex(random_bytes(16));
$pdo->prepare("INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active) VALUES ('g9-super@test.local', :h, 'G9 Test Admin', 'SUPER_ADMIN', :s, 1, 1)")
    ->execute([':h' => password_hash($password, PASSWORD_DEFAULT), ':s' => admin_encrypt_totp_secret($secret)]);
$adminId = (int)$pdo->lastInsertId();

// A second, distinct admin for the APPROVED batch's approver — G6's
// chk_payout_four_eyes CHECK genuinely enforces created != approved now
// (this schema loads for real as of G6), so a single-admin fixture would
// be rejected, not a quirk of this test.
$password2 = bin2hex(random_bytes(16));
$pdo->prepare("INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active) VALUES ('g9-super-b@test.local', :h, 'G9 Test Admin B', 'SUPER_ADMIN', :s, 1, 1)")
    ->execute([':h' => password_hash($password2, PASSWORD_DEFAULT), ':s' => admin_encrypt_totp_secret(random_bytes(20))]);
$adminId2 = (int)$pdo->lastInsertId();

$pdo->prepare(
    "INSERT INTO payout_batches (batch_code, idempotency_key, status, items_count, gross_kurus, pro_net_kurus, platform_fee_kurus, items_json, created_by_admin_id, approved_by_admin_id, approved_at)
     VALUES ('G9-TEST-APPROVED', 'g9-test-approved-idem-key', 'APPROVED', 1, 100000, 88000, 12000, '[]', :creator, :approver, NOW())"
)->execute([':creator' => $adminId, ':approver' => $adminId2]);
$pdo->prepare(
    "INSERT INTO payout_batches (batch_code, idempotency_key, status, items_count, gross_kurus, pro_net_kurus, platform_fee_kurus, items_json, created_by_admin_id)
     VALUES ('G9-TEST-PENDING', 'g9-test-pending-idem-key', 'PENDING_APPROVAL', 1, 50000, 44000, 6000, '[]', :a)"
)->execute([':a' => $adminId]);

$jar = sys_get_temp_dir() . '/g9-dashboard-test-cookies.jar';
@unlink($jar);
$login = adminLogin($jar, $baseUrl, ['email' => 'g9-super@test.local', 'password' => $password, 'secret' => $secret]);
check('admin: logs in with TOTP', $login['ok'] === true);

$dash = httpJson($jar, 'GET', "$baseUrl/api/admin/dashboard.php");
check('dashboard: request succeeds', ($dash['success'] ?? false) === true);
$released = (int)($dash['kpis']['released_to_pro_kurus'] ?? -1);
check("G9: released_to_pro_kurus counts only APPROVED/PAID payout_batches (expected >= 88000, got $released)", $released >= 88000);
check("G9: released_to_pro_kurus excludes PENDING_APPROVAL (got $released, must not include its 44000)", $released < 88000 + 44000);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
