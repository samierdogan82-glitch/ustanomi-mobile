<?php

declare(strict_types=1);

// Run: php tests/php/payment_expiry_test.php   (exit code 1 on failure)
// Abandoned 3DS payments and money that arrives after the order closed.
// The queries run on pdo_sqlite when available.

require_once __DIR__ . '/../../includes/payments/paytr_callback.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Decision matrix for an expired order ---
$a = 'paytr_callback_action';
check('success after expiry -> LATE_SUCCESS (kept for refund)', $a('EXPIRED', 'PAYMENT_FAILED', 'success', 165000, 165000) === 'LATE_SUCCESS');
check('failed after expiry -> DUPLICATE (nothing to do)', $a('EXPIRED', 'PAYMENT_FAILED', 'failed', 0, 165000) === 'DUPLICATE');
check('a second success after LATE_PAID -> DUPLICATE (idempotent)', $a('LATE_PAID', 'PAYMENT_FAILED', 'success', 165000, 165000) === 'DUPLICATE');
check('expiry never turns into a hold: failed job cannot receive funds', !can_transition_escrow('PAYMENT_FAILED', 'FUNDS_HELD_IN_POOL'));

if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    // MySQL's NOW() as used by paytr_fail_payment().
    $pdo->sqliteCreateFunction('NOW', static fn(): string => gmdate('Y-m-d H:i:s'), 0);
    $pdo->exec('CREATE TABLE escrow_transactions (id INTEGER PRIMARY KEY, service_request_id INT, provider TEXT, provider_reference TEXT, checkout_key TEXT, payment_url TEXT,
        amount_cents INT, status TEXT, webhook_verified INT, late_paid_amount_cents INT, late_paid_at TEXT, created_at TEXT)');
    $pdo->exec('CREATE TABLE service_requests (id INTEGER PRIMARY KEY, request_code TEXT, customer_id INT, agreed_amount_cents INT,
        escrow_status TEXT, updated_at TEXT)');
    $pdo->exec("CREATE TABLE leads (id INTEGER PRIMARY KEY, accepted_offer_id INT, assigned_pro_user_id INT, assigned_job_id TEXT,
        service_title TEXT, state TEXT, service_location TEXT DEFAULT 'CUSTOMER', version INT DEFAULT 0)");
    $pdo->exec('CREATE TABLE lead_addresses (lead_id INTEGER PRIMARY KEY, private_address TEXT)');
    $pdo->exec('CREATE TABLE pro_offers (id INTEGER PRIMARY KEY, lead_id INT, state TEXT)');
    check('only FAILED/EXPIRED are fail statuses', (static function () use ($pdo): bool {
        try {
            paytr_fail_payment($pdo, ['id' => 1], ['id' => 1], null, 'HELD');
        } catch (InvalidArgumentException) {
            return true;
        }
        return false;
    })());
    $now = 1_800_000_000;
    $old = gmdate('Y-m-d H:i:s', $now - PAYMENT_PENDING_GRACE_S - 60);
    $fresh = gmdate('Y-m-d H:i:s', $now - 600);
    // Job 1: abandoned 2 h+ ago. Job 2: still within the grace. Job 3: paid.
    $pdo->exec("INSERT INTO service_requests VALUES
        (1, 'JOB-10-100', 7, 165000, 'PENDING_PAYMENT', NULL),
        (2, 'JOB-11-110', 7, 90000, 'PENDING_PAYMENT', NULL),
        (3, 'JOB-12-120', 7, 50000, 'FUNDS_HELD_IN_POOL', NULL)");
    $pdo->exec("INSERT INTO escrow_transactions (id, service_request_id, provider, provider_reference, amount_cents, status, webhook_verified, created_at) VALUES
        (1, 1, 'PAYTR', 'OID1', 165000, 'PENDING', 0, '$old'),
        (2, 2, 'PAYTR', 'OID2', 90000, 'PENDING', 0, '$fresh'),
        (3, 3, 'PAYTR', 'OID3', 50000, 'HELD', 1, '$old')");
    $pdo->exec("INSERT INTO leads (id, accepted_offer_id, assigned_pro_user_id, assigned_job_id, service_title, state, version) VALUES
        (10, 100, 5, 'JOB-10-100', 'Kombi', 'OFFER_ACCEPTED', 3),
        (11, 110, 5, 'JOB-11-110', 'Boya', 'OFFER_ACCEPTED', 1)");
    $pdo->exec("INSERT INTO pro_offers VALUES (100, 10, 'ACCEPTED'), (101, 10, 'PENDING'), (110, 11, 'ACCEPTED')");

    $dry = expire_stale_pending_payments($pdo, $now, PAYMENT_PENDING_GRACE_S, true);
    check('dry run lists the abandoned job and changes nothing', $dry === [1]
        && $pdo->query('SELECT status FROM escrow_transactions WHERE id = 1')->fetchColumn() === 'PENDING');

    $reply = null;
    $gateway = new PaytrGateway('fixture', 'fixture', 'fixture', true,
        static function (string $url, array $data) use (&$reply, $pdo): ?string {
            check('expiry inquiry outside transaction', !$pdo->inTransaction() && $url === PAYTR_STATUS_URL && $data['merchant_oid'] === 'OID1');
            return $reply;
        });
    foreach ([null, '{"status":"success"}', '{"status":"error","err_no":"005"}'] as $reply) {
        check('unknown or paid order never expires', expire_stale_pending_payments($pdo, $now, gateway: $gateway) === []);
    }
    $reply = '{"status":"error","err_no":"004"}';
    $closed = expire_stale_pending_payments($pdo, $now, gateway: $gateway);
    check('only the payment past the grace period expires', $closed === [1]);
    $tx = $pdo->query('SELECT status, webhook_verified FROM escrow_transactions WHERE id = 1')->fetch();
    check('escrow row EXPIRED, not marked as provider-verified', $tx['status'] === 'EXPIRED' && (int)$tx['webhook_verified'] === 0);
    $job = $pdo->query('SELECT escrow_status, request_code FROM service_requests WHERE id = 1')->fetch();
    check('job PAYMENT_FAILED and its code freed for a new attempt', $job['escrow_status'] === 'PAYMENT_FAILED' && $job['request_code'] === 'FAILED-1');
    $lead = $pdo->query('SELECT state, accepted_offer_id, assigned_job_id FROM leads WHERE id = 10')->fetch();
    check('lead reopened for offers', $lead['state'] === 'OPEN_FOR_OFFERS' && $lead['accepted_offer_id'] === null && $lead['assigned_job_id'] === null);
    check('accepted offer back to PENDING, others untouched',
        $pdo->query('SELECT state FROM pro_offers WHERE id = 100')->fetchColumn() === 'PENDING'
        && $pdo->query('SELECT state FROM pro_offers WHERE id = 101')->fetchColumn() === 'PENDING');
    check('payment within the grace keeps its lock', $pdo->query('SELECT state FROM leads WHERE id = 11')->fetchColumn() === 'OFFER_ACCEPTED'
        && $pdo->query('SELECT status FROM escrow_transactions WHERE id = 2')->fetchColumn() === 'PENDING');
    check('held money is never touched', $pdo->query('SELECT status FROM escrow_transactions WHERE id = 3')->fetchColumn() === 'HELD'
        && $pdo->query('SELECT escrow_status FROM service_requests WHERE id = 3')->fetchColumn() === 'FUNDS_HELD_IN_POOL');
    check('running again changes nothing (idempotent)', expire_stale_pending_payments($pdo, $now) === []);

    // A success callback arrives after expiry: charged amount kept for the refund.
    $row = $pdo->query('SELECT id, amount_cents FROM escrow_transactions WHERE id = 1')->fetch();
    paytr_mark_late_paid($pdo, $row, 171000); // installment surcharge included
    $late = $pdo->query('SELECT status, late_paid_amount_cents, webhook_verified FROM escrow_transactions WHERE id = 1')->fetch();
    check('late success kept as LATE_PAID with the charged amount', $late['status'] === 'LATE_PAID' && (int)$late['late_paid_amount_cents'] === 171000 && (int)$late['webhook_verified'] === 1);
    paytr_mark_late_paid($pdo, $row, 100);
    check('late charge is recorded at the actual amount, never inflated', (int)$pdo->query('SELECT late_paid_amount_cents FROM escrow_transactions WHERE id = 1')->fetchColumn() === 100);
    check('the job stays failed: no money enters the pool', $pdo->query('SELECT escrow_status FROM service_requests WHERE id = 1')->fetchColumn() === 'PAYMENT_FAILED');
} else {
    echo "SKIPPED: pdo_sqlite not loaded (expiry flow)\n";
}

// --- Wiring ---
$cb = (string)file_get_contents(__DIR__ . '/../../includes/payments/paytr_callback.php');
check('callback applies LATE_SUCCESS inside its transaction', str_contains($cb, "} elseif (\$action === 'LATE_SUCCESS') {\n            paytr_mark_late_paid(\$pdo, \$tx, \$total);")
    || str_contains($cb, "} elseif (\$action === 'LATE_SUCCESS') {\r\n            paytr_mark_late_paid(\$pdo, \$tx, \$total);"));
$cron = (string)file_get_contents(__DIR__ . '/../../scripts/expire-pending-payments.php');
check('cron is CLI only and supports a dry run', str_contains($cron, "PHP_SAPI !== 'cli'") && str_contains($cron, '--dry-run'));
$esc = (string)file_get_contents(__DIR__ . '/../../api/admin/escrow.php');
$mark = substr($esc, (int)strpos($esc, "\$action === 'mark_late_refunded'"), 2200);
check('recording a refund needs FINANCE, CSRF and a reason', str_contains($mark, "require_admin_permission('escrow.request')")
    && str_contains($mark, 'require_admin_csrf($admin)') && str_contains($mark, 'require_admin_reason($payload)'));
check('only a LATE_PAID row can be marked refunded, under lock', str_contains($mark, 'FOR UPDATE') && str_contains($mark, "\$tx['status'] !== 'LATE_PAID'")
    && str_contains($mark, "WHERE id = :id AND status = 'LATE_PAID'"));
check('the refund record is audited with the amount', str_contains($mark, "'LATE_PAYMENT_REFUND_RECORDED'") && str_contains($mark, "'amount_kurus'"));
check('a provider refund reference is required', str_contains($mark, "'REFUND_REFERENCE_REQUIRED'"));

echo $failures === 0 ? "\nALL PASS\n" : "\n$failures FAILURE(S)\n";
exit($failures === 0 ? 0 : 1);
