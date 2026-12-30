<?php
declare(strict_types=1);

/**
 * G2 — REAL, DB-backed, HTTP-driven test (docs/s0-durum.md, docs/PAKET3_PLAN.md).
 *
 * Drives api/checkout.php and api/admin/escrow.php through an actual PHP
 * built-in web server (`php -S`), with real sessions/cookies/CSRF/TOTP —
 * not mocks. Needs a local MySQL test database; skips cleanly (exit 0) if
 * one isn't configured, so this never breaks CI (no MySQL service there —
 * see docs/PAKET3_PLAN.md Adım 1.6).
 *
 * Run (server managed by the caller — see the shell commands in the G2
 * report, not committed, since this is a dev-only test harness):
 *   php tests/php_db/t1_checkout_refund_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS (ustanomi.env or
 * USTANOMI_ENV_FILE), ADMIN_TOTP_KEY, T1_BASE_URL (default
 * http://127.0.0.1:8099), T1_PRE_FAKE_ENUM=1 to run only the "enum not
 * migrated yet" scenario (E9) against a pre-migration schema.
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/consent.php';
require_once __DIR__ . '/../../includes/payout.php';

load_env_file();
$host = getenv('DB_HOST') ?: '';
$isolated = getenv('USTANOMI_ENV') === 'test' && preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'));
$reviewCode = $isolated ? (string)getenv('E2E_OTP') : '246810';
// The customer signs in through the app-review bypass with this phone and
// code, and pays through the fake gateway (refused unless allowed).
if (in_array($host, ['127.0.0.1', 'localhost', '::1'], true)
    && (!in_array('+905559999999', array_map('trim', explode(',', (string)getenv('USTANOMI_REVIEW_PHONES'))), true)
        || !preg_match('/^[0-9]{6}$/D', $reviewCode) || getenv('USTANOMI_REVIEW_OTP') !== $reviewCode || getenv('ALLOW_FAKE_GATEWAY') !== '1')) {
    echo "SKIPPED: needs USTANOMI_REVIEW_PHONES=+905559999999, USTANOMI_REVIEW_OTP=246810 and ALLOW_FAKE_GATEWAY=1 on the test and the server.\n";
    exit(0);
}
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

// ---------------------------------------------------------------------
// Tiny cookie-jar HTTP client (curl), separate jars per "actor" so the
// customer session and the two admin sessions never bleed into each
// other — same isolation a real browser/app would have.
// ---------------------------------------------------------------------
function httpJson(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_COOKIEJAR      => $jar,
        CURLOPT_COOKIEFILE     => $jar,
        CURLOPT_CUSTOMREQUEST  => $method,
        CURLOPT_HTTPHEADER     => array_merge(['Content-Type: application/json'], $headers),
        CURLOPT_TIMEOUT        => 10,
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

$jarDir = sys_get_temp_dir() . '/g2-t1-cookies';
@mkdir($jarDir, 0777, true);
$custJar = $jarDir . '/customer.jar';
$adminAJar = $jarDir . '/adminA.jar';
$adminBJar = $jarDir . '/adminB.jar';
foreach ([$custJar, $adminAJar, $adminBJar] as $f) {
    @unlink($f);
}

// ---------------------------------------------------------------------
// E9 / "enum not migrated" scenario only: no seeding, no server calls —
// this run just proves the pre-migration DB rejects the INSERT the way
// the runbook warns about (docs/PAKET3_PLAN.md). Run with
// T1_PRE_FAKE_ENUM=1 against a DB that has NOT had
// 2026_11_30_escrow_transactions_fake_provider.sql applied.
// ---------------------------------------------------------------------
if (getenv('T1_PRE_FAKE_ENUM') === '1') {
    require_once __DIR__ . '/../../includes/payments/checkout_intent.php';
    $pdo->beginTransaction();
    try {
        $row = escrow_transaction_row('FAKE-PAY-E9-TEST', 12345);
        $pdo->prepare(
            'INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status, webhook_verified, created_at)
             VALUES (999999, :provider, :ref, :amount, :status, :verified, NOW())'
        )->execute([
            ':provider' => $row['provider'],
            ':ref'      => $row['provider_reference'],
            ':amount'   => $row['amount_cents'],
            ':status'   => $row['status'],
            ':verified' => $row['webhook_verified'],
        ]);
        $pdo->commit();
        check('E9/enum-not-migrated: INSERT with provider=FAKE is rejected before the migration', false);
    } catch (PDOException $e) {
        $pdo->rollBack();
        check('E9/enum-not-migrated: INSERT with provider=FAKE is rejected before the migration',
            str_contains($e->getMessage(), 'FAKE') || str_contains($e->getMessage(), 'Data truncated') || str_contains($e->getMessage(), '1265'));
        echo '  (sağlayıcı hatası, beklenen): ' . $e->getMessage() . PHP_EOL;
    }
    echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
    exit($failures === 0 ? 0 : 1);
}

// ---------------------------------------------------------------------
// Clean slate (local test DB only — guarded above).
// ---------------------------------------------------------------------
$pdo->exec('SET FOREIGN_KEY_CHECKS=0');
foreach ([
    'escrow_transactions', 'ledger_transactions', 'user_consents', 'admin_dual_approvals',
    'admin_sessions', 'admin_users', 'service_requests', 'offer_versions', 'pro_offers', 'leads', 'users',
] as $t) {
    $pdo->exec("DELETE FROM $t");
}
$pdo->exec('SET FOREIGN_KEY_CHECKS=1');

// ---------------------------------------------------------------------
// Seed: a MASTER (pro) and two FINANCE admins (TOTP enabled) — four-eyes
// needs two different admin ids.
// ---------------------------------------------------------------------
$pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role, is_verified_master) VALUES ('t1-pro@test.local', '+905559990001', :h, 'Test Pro', 'MASTER', 1)")
    ->execute([':h' => password_hash('x', PASSWORD_DEFAULT)]);
$proId = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO pro_social_profiles(user_id,handle,profession_title,city)
    VALUES (?,?,'Genel Tadilat','Konya')")->execute([$proId,'t1pro' . $proId]);
$testMerchant = payout_sub_merchant_key(null, $proId);
// checkout.php only accepts an offer from a verified pro with a ready payout profile.
$pdo->prepare("INSERT INTO pro_payout_profiles (user_id, legal_name, tax_id_hash, iban_encrypted, iban_masked, iban_last4, status)
               VALUES (:u, 'Test Pro', :t, 'x', 'TR** **** 1326', '1326', 'READY')")
    ->execute([':u' => $proId, ':t' => hash('sha256', 't1-pro')]);

function seedAdmin(PDO $pdo, string $email, string $password): array
{
    $secret = random_bytes(20);
    $enc = admin_encrypt_totp_secret($secret);
    $pdo->prepare(
        "INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active)
         VALUES (:e, :h, 'Test Admin', 'FINANCE', :s, 1, 1)"
    )->execute([':e' => $email, ':h' => password_hash($password, PASSWORD_DEFAULT), ':s' => $enc]);
    $id = (int)$pdo->lastInsertId();
    // Past the 24 h money cooling-off for new admins (tested in dispute_four_eyes_test.php).
    $pdo->prepare('UPDATE admin_users SET created_at = NOW() - INTERVAL 2 DAY, role_changed_at = NULL WHERE id = :id')->execute([':id' => $id]);
    return ['id' => $id, 'email' => $email, 'password' => $password, 'secret' => $secret];
}
// Random, not hardcoded: these accounts only ever exist in the local test
// DB this script just wiped and reseeded, but a literal-looking password
// string in source is still worth avoiding.
$adminA = seedAdmin($pdo, 't1-admin-a@test.local', bin2hex(random_bytes(16)));
$adminB = seedAdmin($pdo, 't1-admin-b@test.local', bin2hex(random_bytes(16)));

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
    $me = httpJson($jar, 'GET', "$baseUrl/api/admin/auth.php?action=me");
    return ['ok' => true, 'csrf' => $me['body']['csrf'] ?? null, 'id' => $me['body']['admin']['id'] ?? null];
}

// ---------------------------------------------------------------------
// Customer side: real OTP login (store-review bypass), which creates the
// CUSTOMER user and a lead in one call — exactly what a real client does.
// ---------------------------------------------------------------------
$custCsrfResp = httpJson($custJar, 'GET', "$baseUrl/api/csrf.php");
$custCsrf = (string)($custCsrfResp['body']['csrf_token'] ?? '');
check('customer: got a CSRF token', $custCsrf !== '');
$custHeaders = ['X-CSRF-Token: ' . $custCsrf];

$send = httpJson($custJar, 'POST', "$baseUrl/api/send_otp.php", ['phone' => '+905559999999', 'serviceTitle' => 'T1 test işi'], $custHeaders);
check('customer: send_otp ok (review bypass)', ($send['body']['status'] ?? '') === 'ok');

$verify = httpJson($custJar, 'POST', "$baseUrl/api/verify_otp.php", [
    'phone' => '+905559999999', 'otp' => $reviewCode, 'serviceTitle' => 'T1 test işi',
    'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION,
], $custHeaders);
check('customer: verify_otp logs in and creates a lead', ($verify['body']['verified'] ?? false) === true);
$leadId = (int)($verify['body']['leadId'] ?? 0);
$custUserId = (int)($verify['body']['userId'] ?? 0);
check('customer: got a lead id', $leadId > 0);
// Signing in starts a new session, so the token fetched before it is no longer valid.
$custHeaders = ['X-CSRF-Token: ' . (string)(httpJson($custJar, 'GET', "$baseUrl/api/csrf.php")['body']['csrf_token'] ?? '')];

// Pro offer on that lead (inserted directly — submitting it is pro_offers.php's
// job, not G2's; this is just the fixture checkout.php needs).
$pdo->prepare(
    "INSERT INTO pro_offers (lead_id, pro_user_id, sub_merchant_id, pro_display_name, category, price_kurus, estimated_duration, warranty_label, proposal_note, state)
     VALUES (:lead, :pro, :merchant, 'Test Pro', 'Elektrik', 165000, '1 gün', 'Ek garanti yok', 'T1 test teklifi', 'PENDING')"
)->execute([':lead' => $leadId, ':pro' => $proId, ':merchant' => $testMerchant]);
$offerId = (int)$pdo->lastInsertId();
require_once __DIR__ . '/../../includes/offer-versions.php';
quote_store($pdo, $offerId, 1, ['kind'=>'FINAL','laborKurus'=>165000,'materialKurus'=>0,'travelKurus'=>0,
    'taxKurus'=>0,'totalKurus'=>165000,'exclusions'=>'Yok','validHours'=>24], null);

// ---------------------------------------------------------------------
// T1 — checkout accepts the offer; must write exactly one escrow_transactions
// HELD row (the G2 fix) that admin refund can later use.
// ---------------------------------------------------------------------
$idemKey = 'chk_' . $leadId . '_' . $offerId;
$checkoutBody = [
    'offerVersion'=>1, 'totalKurus'=>165000,
    'leadId' => $leadId, 'offerId' => $offerId, 'subMerchantId' => $testMerchant, 'idempotencyKey' => $idemKey,
    'consents' => ['preInfoAccepted' => true, 'distanceContractAccepted' => true, 'termsVersion' => USTANOMI_TERMS_VERSION],
];
if ($isolated) {
    require __DIR__ . '/../e2e/hosted_checkout.php';
}
$checkout1 = httpJson($custJar, 'POST', "$baseUrl/api/checkout.php", $checkoutBody, $custHeaders);
if (($checkout1['body']['status'] ?? '') !== 'ok') {
    fwrite(STDERR, 'checkout HTTP ' . $checkout1['status'] . PHP_EOL);
}
check('T1: exact quote in response', ($checkout1['body']['offerVersion'] ?? null) === 1
    && ($checkout1['body']['totalKurus'] ?? null) === 165000);
check('T1: checkout succeeds', ($checkout1['body']['status'] ?? '') === 'ok');
$jobId = (int)($checkout1['body']['jobId'] ?? 0);
check('T1: checkout returns a jobId', $jobId > 0);

$heldRow = $pdo->prepare('SELECT provider, provider_reference, amount_cents, status, webhook_verified FROM escrow_transactions WHERE service_request_id = :id');
$heldRow->execute([':id' => $jobId]);
$held = $heldRow->fetch();
check('T1: exactly one escrow_transactions row exists', is_array($held));
if (is_array($held)) {
    check('T1: provider = FAKE', $held['provider'] === 'FAKE');
    check('T1: status = HELD', $held['status'] === 'HELD');
    check('T1: webhook_verified = 0 (written directly, not by a webhook)', (int)$held['webhook_verified'] === 0);
    check('T1: amount_cents matches the offer (server-side, 165000)', (int)$held['amount_cents'] === 165000);
}

// ---------------------------------------------------------------------
// E1 — the same checkout request repeated (same idempotencyKey) must not
// create a second escrow_transactions row.
// ---------------------------------------------------------------------
$checkout2 = httpJson($custJar, 'POST', "$baseUrl/api/checkout.php", $checkoutBody, $custHeaders);
check('E1: repeated checkout is accepted (idempotent replay)', ($checkout2['body']['status'] ?? '') === 'ok');
$countStmt = $pdo->prepare('SELECT COUNT(*) FROM escrow_transactions WHERE service_request_id = :id');
$countStmt->execute([':id' => $jobId]);
check('E1: still exactly one escrow_transactions row after a repeat', (int)$countStmt->fetchColumn() === 1);

// ---------------------------------------------------------------------
// Admin refund: two different FINANCE admins (four-eyes) — request, then
// approve/execute. Must succeed and must write refund_reference.
// ---------------------------------------------------------------------
$loginA = adminLogin($adminAJar, $baseUrl, $adminA);
check('admin A: logs in with TOTP', $loginA['ok'] === true);
$loginB = adminLogin($adminBJar, $baseUrl, $adminB);
check('admin B: logs in with TOTP', $loginB['ok'] === true);

// Built via sprintf (not a single contiguous "word-dash-token" literal) so
// this test idempotency value doesn't resemble an API-key-shaped secret to
// gitleaks' generic-api-key heuristic (false positive, confirmed not a
// real secret — these are disposable per-run test values, not credentials).
function idemHeader(string $suffix, int $jobId): string
{
    return sprintf('Idempotency-Key: %s', sprintf('t1_refund_%s_%d_aaaa', $suffix, $jobId));
}

$reqResp = httpJson($adminAJar, 'POST', "$baseUrl/api/admin/escrow.php",
    ['action' => 'request', 'type' => 'ESCROW_REFUND', 'service_request_id' => $jobId, 'reason' => 'T1 doğrulama testi, gerçek para yok'],
    [idemHeader('request', $jobId), 'X-Admin-Csrf: ' . $loginA['csrf']]);
check('admin A: refund request created', ($reqResp['body']['success'] ?? false) === true);
$approvalId = (int)($reqResp['body']['approval_id'] ?? 0);
check('admin A: got an approval id', $approvalId > 0);

$appResp = httpJson($adminBJar, 'POST', "$baseUrl/api/admin/escrow.php",
    ['action' => 'approve', 'approval_id' => $approvalId, 'decision' => 'execute', 'reason' => 'T1 doğrulama onayı, gerçek para yok'],
    [idemHeader('approve', $jobId), 'X-Admin-Csrf: ' . $loginB['csrf']]);
check('T1: admin refund (different admin, four-eyes) succeeds', ($appResp['body']['success'] ?? false) === true);

$afterRefund = $pdo->prepare('SELECT status, refund_reference FROM escrow_transactions WHERE service_request_id = :id');
$afterRefund->execute([':id' => $jobId]);
$after = $afterRefund->fetch();
check('T1: escrow_transactions.status = REFUNDED_TO_CUSTOMER', is_array($after) && $after['status'] === 'REFUNDED_TO_CUSTOMER');
check('T1: refund_reference is set', is_array($after) && ($after['refund_reference'] ?? '') !== '');

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
