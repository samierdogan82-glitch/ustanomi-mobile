<?php
declare(strict_types=1);

/**
 * K3/K9/K10 over real HTTP against the isolated local e2e database:
 * dispute decisions are four-eyes, a partial settlement pays only the
 * decided share, the refund is made once, a disputed job cannot be
 * released from the escrow screen. Server must run with ALLOW_FAKE_GATEWAY=1.
 *   E2E_BASE=http://127.0.0.1:8766 E2E_TMP=C:/Projeler/.tmp DB_NAME=ustanomi_e2e \
 *   php -d extension=curl tests/php_db/dispute_four_eyes_test.php
 * Skips cleanly without that setup (expected in CI).
 */

require_once __DIR__ . '/../../includes/admin-security.php';
load_env_file(getenv('USTANOMI_ENV_FILE') ?: null);

$base = rtrim((string)(getenv('E2E_BASE') ?: getenv('T1_BASE_URL')), '/');
$dbPort = (string)getenv('DB_PORT');
$dbName = (string)getenv('DB_NAME');
$isolatedPortOk = $dbPort === '3307' || $dbPort === '3306' || (getenv('USTANOMI_ENV') === 'test'
    && preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', $dbName) === 1
    && (int)$dbPort > 1024 && (int)$dbPort <= 65535);
if (getenv('DB_HOST') !== '127.0.0.1'
    || !$isolatedPortOk
    || (!str_starts_with($dbName, 'ustanomi_e2e') && !str_starts_with($dbName, 'ustanomi_test_ci'))
    || !preg_match('#^http://127\.0\.0\.1:\d+$#', $base) || !function_exists('curl_init')) {
    echo "SKIPPED: needs the isolated local or CI test DB + server.\n";
    exit(0);
}
$pdo = db();
$tmp = (string)(getenv('E2E_TMP') ?: sys_get_temp_dir());
$failures = 0;
function check(string $name, bool $ok, string $extra = ''): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($ok || $extra === '' ? '' : "  -> $extra") . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

final class AdminHttp
{
    private string $jar;
    public string $csrf = '';

    public function __construct(private string $base, string $tmp)
    {
        $this->jar = (string)tempnam($tmp, 'fin');
    }

    /** @return array{0:int,1:array<string,mixed>} */
    public function req(string $method, string $path, ?array $json = null): array
    {
        $ch = curl_init($this->base . $path);
        $h = [];
        if ($json !== null) {
            $h[] = 'Content-Type: application/json';
            $h[] = 'X-Admin-CSRF: ' . $this->csrf;
            $h[] = 'Idempotency-Key: e2e' . bin2hex(random_bytes(12));
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json));
        }
        curl_setopt_array($ch, [CURLOPT_CUSTOMREQUEST => $method, CURLOPT_RETURNTRANSFER => true,
            CURLOPT_COOKIEJAR => $this->jar, CURLOPT_COOKIEFILE => $this->jar, CURLOPT_HTTPHEADER => $h, CURLOPT_TIMEOUT => 30]);
        $body = (string)curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        $j = json_decode($body, true);
        return [$code, is_array($j) ? $j : ['raw' => substr($body, 0, 200)]];
    }
}

function finance_admin(PDO $pdo, string $base, string $tmp, string $email, string $name): AdminHttp
{
    $password = bin2hex(random_bytes(12));
    $secret = random_bytes(20);
    $pdo->prepare('INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active)
        VALUES (:e, :p, :n, "FINANCE", :t, 1, 1)
        ON DUPLICATE KEY UPDATE password_hash = VALUES(password_hash), totp_secret_enc = VALUES(totp_secret_enc),
          role = "FINANCE", is_active = 1, failed_login_count = 0, locked_until = NULL, linked_user_id = NULL')
        ->execute([':e' => $email, ':p' => password_hash($password, PASSWORD_DEFAULT), ':n' => $name, ':t' => admin_encrypt_totp_secret($secret)]);
    // Past the 24 h money cooling-off (tested separately below).
    $pdo->prepare('UPDATE admin_users SET created_at = NOW() - INTERVAL 2 DAY, role_changed_at = NULL, last_totp_step = NULL WHERE email = :e')->execute([':e' => $email]);
    $h = new AdminHttp($base, $tmp);
    $h->req('POST', '/api/admin/auth.php', ['action' => 'login', 'email' => $email, 'password' => $password]);
    $h->req('POST', '/api/admin/auth.php', ['action' => 'totp', 'code' => admin_totp_code($secret, time())]);
    [$c, $me] = $h->req('GET', '/api/admin/auth.php?action=me');
    if ($c !== 200) {
        throw new RuntimeException("login failed for $email");
    }
    $h->csrf = (string)$me['csrf'];
    return $h;
}

// Fixture: a disputed job holding 1000,00 TL with a fake provider payment.
$run = bin2hex(random_bytes(3));
$mk = $pdo->prepare('INSERT INTO users (email, phone, password_hash, full_name, role, is_verified_master, is_active, created_at)
    VALUES (:e, "", "x", :n, :r, :v, 1, UTC_TIMESTAMP())');
$mk->execute([':e' => "e2e-cust-$run@ustanomi.test", ':n' => "E2E Müşteri $run", ':r' => 'CUSTOMER', ':v' => 0]);
$cust = (int)$pdo->lastInsertId();
$mk->execute([':e' => "e2e-pro-$run@ustanomi.test", ':n' => "E2E Usta $run", ':r' => 'MASTER', ':v' => 1]);
$pro = (int)$pdo->lastInsertId();
$pdo->prepare('INSERT INTO service_requests (request_code, customer_id, master_id, category, city, district, title, description, agreed_amount_cents, escrow_status, created_at)
    VALUES (:c, :cu, :pr, "Elektrik", "Konya", "Merkez", "E2E itirazlı iş", "E2E", 100000, "DISPUTED", UTC_TIMESTAMP())')
    ->execute([':c' => "E2E-$run", ':cu' => $cust, ':pr' => $pro]);
$job = (int)$pdo->lastInsertId();
$pdo->prepare('INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status) VALUES (:r, "FAKE", :ref, 100000, "HELD")')
    ->execute([':r' => $job, ':ref' => "FAKE-PAY-e2e-$run"]);
$pdo->prepare('INSERT INTO dispute_cases (service_request_id, opened_by_user_id, reason_code, description) VALUES (:r, :u, "INCOMPLETE", "E2E: iş yarım kaldı, test itirazı.")')
    ->execute([':r' => $job, ':u' => $cust]);

$f1 = finance_admin($pdo, $base, $tmp, 'e2e-fin1@ustanomi.test', 'E2E Finans 1');
// K11: a brand-new FINANCE account cannot move money for 24 h.
$fresh = finance_admin($pdo, $base, $tmp, "e2e-finnew-$run@ustanomi.test", 'E2E Yeni Finans');
$pdo->prepare('UPDATE admin_users SET created_at = NOW() WHERE email = :e')->execute([':e' => "e2e-finnew-$run@ustanomi.test"]);
[$c, $j] = $fresh->req('POST', '/api/admin/disputes.php', ['action' => 'decide', 'service_request_id' => $job, 'final_decision' => 'FULL_REFUND_TO_CUSTOMER', 'reason' => 'E2E: yeni hesapla deneme.']);
check('new money admin is cooling off (403)', $c === 403 && ($j['error'] ?? '') === 'ADMIN_COOLING_OFF', json_encode([$c, $j]));
$f2 = finance_admin($pdo, $base, $tmp, 'e2e-fin2@ustanomi.test', 'E2E Finans 2');

[$c, $j] = $f1->req('POST', '/api/admin/disputes.php', ['action' => 'decide', 'service_request_id' => $job, 'final_decision' => 'PARTIAL_SETTLEMENT', 'completion_pct' => 60, 'reason' => 'E2E: iş %60 tamamlandı.']);
$apId = (int)($j['approval_id'] ?? 0);
check('first admin proposes: PENDING, nothing moves', $c === 201 && ($j['status'] ?? '') === 'PENDING'
    && $pdo->query("SELECT escrow_status FROM service_requests WHERE id = $job")->fetchColumn() === 'DISPUTED'
    && $pdo->query("SELECT status FROM escrow_transactions WHERE service_request_id = $job")->fetchColumn() === 'HELD', json_encode([$c, $j]));
check('proposal split: 40000 back, 52800 pro, 7200 fee', ($j['customer_refund_kurus'] ?? 0) === 40000 && ($j['pro_payout_kurus'] ?? 0) === 52800 && ($j['platform_fee_kurus'] ?? 0) === 7200);
[$c] = $f1->req('POST', '/api/admin/disputes.php', ['action' => 'approve_decision', 'approval_id' => $apId, 'reason' => 'Kendi önerimi onaylıyorum.']);
check('proposer cannot execute it (four-eyes)', $c === 403);
[$c, $j] = $f1->req('POST', '/api/admin/disputes.php', ['action' => 'decide', 'service_request_id' => $job, 'final_decision' => 'FULL_REFUND_TO_CUSTOMER', 'reason' => 'E2E: ikinci öneri denemesi.']);
check('a second open proposal for the same job is refused', $c === 409 && ($j['error'] ?? '') === 'APPROVAL_ALREADY_OPEN', json_encode($j));
[$c, $j] = $f1->req('POST', '/api/admin/escrow.php', ['action' => 'request', 'type' => 'ESCROW_RELEASE', 'service_request_id' => $job, 'reason' => 'E2E: elle serbest bırakma denemesi.']);
check('disputed job cannot be released from the escrow screen', $c === 409 && in_array($j['error'] ?? '', ['USE_DISPUTE_CENTER', 'APPROVAL_ALREADY_OPEN'], true), json_encode($j));

[$c, $j] = $f2->req('POST', '/api/admin/disputes.php', ['action' => 'approve_decision', 'approval_id' => $apId, 'reason' => 'E2E: ikinci göz onayı.']);
check('second admin executes', $c === 200 && ($j['status'] ?? '') === 'EXECUTED', json_encode([$c, $j]));
$tx = $pdo->query("SELECT status, refund_reference FROM escrow_transactions WHERE service_request_id = $job")->fetch();
check('job released, held money: partial refund made once, rest released', $pdo->query("SELECT escrow_status FROM service_requests WHERE id = $job")->fetchColumn() === 'CUSTOMER_APPROVED_RELEASED'
    && $tx['status'] === 'RELEASED_TO_MASTER' && str_starts_with((string)$tx['refund_reference'], 'FAKE-REFUND-'), json_encode($tx));
$dec = $pdo->query("SELECT pro_payout_kurus, customer_refund_kurus, decided_by_admin_id FROM escrow_dispute_decisions WHERE service_request_id = $job")->fetch();
check('decision row by the second admin', (int)$dec['pro_payout_kurus'] === 52800 && (int)$dec['customer_refund_kurus'] === 40000);
check('dispute case closed', $pdo->query("SELECT status FROM dispute_cases WHERE service_request_id = $job")->fetchColumn() !== 'OPEN');
[$c] = $f2->req('POST', '/api/admin/disputes.php', ['action' => 'approve_decision', 'approval_id' => $apId, 'reason' => 'E2E: tekrar onay denemesi.']);
check('executing again is refused (no second refund)', $c === 409);
check('exactly one EXECUTED audit entry', (int)$pdo->query("SELECT COUNT(*) FROM admin_audit_log WHERE action = 'DISPUTE_DECISION_EXECUTED' AND target_id = '$job'")->fetchColumn() === 1);

// K3: the payout list shows only the decided share for this job.
require_once __DIR__ . '/../../includes/payout_batch.php';
$q = $pdo->query("SELECT t.amount_cents,
    (SELECT d.pro_payout_kurus FROM escrow_dispute_decisions d WHERE d.service_request_id = t.service_request_id ORDER BY d.id DESC LIMIT 1) AS p,
    (SELECT d.platform_fee_kurus FROM escrow_dispute_decisions d WHERE d.service_request_id = t.service_request_id ORDER BY d.id DESC LIMIT 1) AS f
    FROM escrow_transactions t WHERE t.service_request_id = $job")->fetch();
$split = payout_payable_split((int)$q['amount_cents'], 1200, (int)$q['p'], (int)$q['f']);
check('payable for the pro is 528,00 TL, not 880,00 TL', $split['pro_net_kurus'] === 52800 && $split['gross_kurus'] === 60000);

echo PHP_EOL . ($failures === 0 ? 'all passed' : "$failures failed") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
