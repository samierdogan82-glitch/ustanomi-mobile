<?php
declare(strict_types=1);

/**
 * G7 — real DB+HTTP test: admin dashboard "Günlük/Haftalık Ciro" must
 * exclude REFUNDED_TO_CUSTOMER escrow_transactions rows (docs/ILERLEME.md
 * G7). Needs a local MySQL test database; skips cleanly (exit 0) if one
 * isn't configured, so this never breaks CI.
 *
 * Run: php tests/php_db/g7_dashboard_revenue_test.php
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
    $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    $json = is_string($raw) ? json_decode($raw, true) : null;
    return ['status' => $status, 'body' => is_array($json) ? $json : ['_raw' => $raw]];
}

function adminLogin(string $jar, string $baseUrl, array $admin): array
{
    $r1 = httpJson($jar, 'POST', "$baseUrl/api/admin/auth.php", ['action' => 'login', 'email' => $admin['email'], 'password' => $admin['password']]);
    if (($r1['body']['next'] ?? '') !== 'TOTP') {
        return ['ok' => false, 'step' => 'login', 'body' => $r1['body']];
    }
    $code = admin_totp_code($admin['secret'], time());
    $r2 = httpJson($jar, 'POST', "$baseUrl/api/admin/auth.php", ['action' => 'totp', 'code' => $code]);
    if (($r2['body']['success'] ?? false) !== true) {
        return ['ok' => false, 'step' => 'totp', 'body' => $r2['body']];
    }
    return ['ok' => true];
}

// ---------------------------------------------------------------------
// Fixture: a fresh SUPER_ADMIN (so dashboard.view is always allowed
// regardless of RBAC changes) plus 3 escrow_transactions rows dated
// today — one of each status. A pure-query test, so the service_requests
// rows are seeded directly rather than driven through checkout.php.
// ---------------------------------------------------------------------
$pdo->exec('SET FOREIGN_KEY_CHECKS=0');
$pdo->exec("DELETE FROM escrow_transactions WHERE provider_reference LIKE 'G7-TEST-%'");
$pdo->exec("DELETE FROM service_requests WHERE request_code LIKE 'UST-G7-TEST-%'");
$pdo->exec('SET FOREIGN_KEY_CHECKS=1');
$pdo->exec("DELETE FROM admin_users WHERE email = 'g7-super@test.local'");

$custId = (int)$pdo->query('SELECT id FROM users LIMIT 1')->fetchColumn();
if ($custId <= 0) {
    echo "SKIPPED: no users row to attach fixture service_requests to.\n";
    exit(0);
}

$reqIds = [];
foreach (['HELD', 'RELEASED_TO_MASTER', 'REFUNDED_TO_CUSTOMER'] as $i => $status) {
    $code = 'UST-G7-TEST-' . $i;
    $pdo->prepare(
        "INSERT INTO service_requests (request_code, customer_id, category, city, district, title, description, agreed_amount_cents, escrow_status, created_at)
         VALUES (:code, :cust, 'Elektrik', 'İstanbul', 'Kadıköy', 'G7 fixture', 'G7 dashboard revenue test fixture.', 100000, 'FUNDS_HELD_IN_POOL', NOW())"
    )->execute([':code' => $code, ':cust' => $custId]);
    $reqId = (int)$pdo->lastInsertId();
    $reqIds[$status] = $reqId;
    $pdo->prepare(
        "INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status, webhook_verified, created_at)
         VALUES (:req, 'FAKE', :ref, 100000, :status, 0, NOW())"
    )->execute([':req' => $reqId, ':ref' => 'G7-TEST-' . $i, ':status' => $status]);
}

$secret = random_bytes(20);
$password = bin2hex(random_bytes(16));
$pdo->prepare("INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active) VALUES ('g7-super@test.local', :h, 'G7 Test Admin', 'SUPER_ADMIN', :s, 1, 1)")
    ->execute([':h' => password_hash($password, PASSWORD_DEFAULT), ':s' => admin_encrypt_totp_secret($secret)]);

$jar = sys_get_temp_dir() . '/g7-dashboard-test-cookies.jar';
@unlink($jar);
$login = adminLogin($jar, $baseUrl, ['email' => 'g7-super@test.local', 'password' => $password, 'secret' => $secret]);
check('admin: logs in with TOTP', $login['ok'] === true);

$expected = 100000 + 100000; // HELD + RELEASED_TO_MASTER only, REFUNDED_TO_CUSTOMER excluded

$dash = httpJson($jar, 'GET', "$baseUrl/api/admin/dashboard.php");
check('dashboard: request succeeds', ($dash['body']['success'] ?? false) === true);
$revenueToday = (int)($dash['body']['kpis']['revenue_today_kurus'] ?? -1);
$revenueWeek = (int)($dash['body']['kpis']['revenue_week_kurus'] ?? -1);
check("G7: revenue_today_kurus excludes REFUNDED_TO_CUSTOMER (expected $expected, got $revenueToday)", $revenueToday === $expected);
check("G7: revenue_week_kurus excludes REFUNDED_TO_CUSTOMER (expected $expected, got $revenueWeek)", $revenueWeek === $expected);

// ---------------------------------------------------------------------
// Adım 4 madde 4 tutarlılık kontrolü (G9 adayı, sadece raporlanır, burada
// DÜZELTİLMEZ): "Havuzda Bekleyen" KPI'si bu fixture'daki HELD toplamıyla
// tutarlı mı?
// ---------------------------------------------------------------------
$heldInPool = (int)($dash['body']['kpis']['held_in_pool_kurus'] ?? -1);
echo "INFO held_in_pool_kurus (tüm DB, sadece bu fixture değil) = $heldInPool" . PHP_EOL;

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
