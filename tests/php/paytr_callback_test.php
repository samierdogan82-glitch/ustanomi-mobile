<?php

declare(strict_types=1);

// Run: php tests/php/paytr_callback_test.php   (exit code 1 on failure)
// Pure parts of the PayTR callback / checkout wiring (no database).

require_once __DIR__ . '/../../includes/payments/gateway_factory.php';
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

// --- Escrow state machine ---
check('pending payment can fail', can_transition_escrow('PENDING_PAYMENT', 'PAYMENT_FAILED'));
check('pending payment can be held', can_transition_escrow('PENDING_PAYMENT', 'FUNDS_HELD_IN_POOL'));
check('failed payment is terminal', !can_transition_escrow('PAYMENT_FAILED', 'FUNDS_HELD_IN_POOL'));
check('held funds cannot fail', !can_transition_escrow('FUNDS_HELD_IN_POOL', 'PAYMENT_FAILED'));

// --- Callback decision matrix ---
$a = 'paytr_callback_action';
check('success on pending -> HOLD', $a('PENDING', 'PENDING_PAYMENT', 'success', 165000, 165000) === 'HOLD');
check('unverified excess blocked', $a('PENDING', 'PENDING_PAYMENT', 'success', 171000, 165000) === 'AMOUNT_MISMATCH');
check('confirmed surcharge accepted', $a('PENDING', 'PENDING_PAYMENT', 'success', 171000, 165000, 3) === 'HOLD');
check('one kurus excess blocked', $a('PENDING','PENDING_PAYMENT','success',2,1) === 'AMOUNT_MISMATCH');
check('tiny amounts stay exact', paytr_decimal_kurus('0,01') === 1 && paytr_decimal_kurus('0.1') === 10
    && paytr_decimal_kurus('0.001') === null && paytr_decimal_kurus(0.1) === null && paytr_decimal_kurus('1e3') === null);
$proof = ['status'=>'success', 'currency'=>'TL', 'test_mode'=>'1', 'payment_amount'=>'1650', 'payment_total'=>'1710.00', 'taksit'=>'3'];
check('exact query result matches', paytr_verified_installments($proof,'OID',165000,171000,true) === 3);
foreach (['test_mode'=>'0','merchant_oid'=>'OTHER','currency'=>'USD','payment_total'=>'1710.01','payment_amount'=>'1649.99',
    'taksit'=>'0','returns'=>[['refund'=>'1.00']],'status'=>'error'] as $field=>$value) {
    check('reject inconsistent ' . $field, paytr_verified_installments([$field=>$value]+$proof,'OID',165000,171000,true) === null);
}
check('less than price -> AMOUNT_MISMATCH', $a('PENDING', 'PENDING_PAYMENT', 'success', 100, 165000) === 'AMOUNT_MISMATCH');
check('failed on pending -> FAIL', $a('PENDING', 'PENDING_PAYMENT', 'failed', 0, 165000) === 'FAIL');
check('repeat success after HOLD -> DUPLICATE', $a('HELD', 'FUNDS_HELD_IN_POOL', 'success', 165000, 165000) === 'DUPLICATE');
check('late failed after HOLD -> DUPLICATE (money stays held)', $a('HELD', 'FUNDS_HELD_IN_POOL', 'failed', 0, 165000) === 'DUPLICATE');
check('repeat failed after FAIL -> DUPLICATE', $a('FAILED', 'PAYMENT_FAILED', 'failed', 0, 165000) === 'DUPLICATE');
check('unknown merchant_oid -> UNKNOWN_ORDER', $a(null, '', 'success', 165000, 0) === 'UNKNOWN_ORDER');
check('charged but job moved on -> LATE_SUCCESS (refund, never drop)', $a('PENDING', 'REFUNDED', 'success', 165000, 165000) === 'LATE_SUCCESS');
check('failed but job moved on -> STATE_CONFLICT', $a('PENDING', 'REFUNDED', 'failed', 0, 165000) === 'STATE_CONFLICT');
check('unknown status -> UNKNOWN_STATUS', $a('PENDING', 'PENDING_PAYMENT', 'weird', 165000, 165000) === 'UNKNOWN_STATUS');

// --- Buyer ---
$urls = paytr_return_urls('https://ustanomi.com/');
check('return urls under /payment/return', $urls['ok'] === 'https://ustanomi.com/payment/return?result=ok' && $urls['fail'] === 'https://ustanomi.com/payment/return?result=fail');
$b = checkout_buyer_for(['id' => 7, 'email' => '905551112233@phone.ustanomi.invalid', 'full_name' => 'Ali Veli', 'phone' => '+905551112233', 'city' => 'İstanbul'], '85.34.1.2', 'Boya', 'https://ustanomi.com');
check('phone placeholder email replaced', $b->email === 'u7@ustanomi.com');
check('buyer keeps name/phone/city', $b->name === 'Ali Veli' && $b->phone === '+905551112233' && $b->address === 'İstanbul');
check('buyer ok url', $b->okUrl === 'https://ustanomi.com/payment/return?result=ok');
$real = checkout_buyer_for(['id' => 8, 'email' => 'ali@example.com'], '1.1.1.1', 'x', 'https://ustanomi.com');
check('real email kept', $real->email === 'ali@example.com');
check('missing email -> placeholder', checkout_buyer_for(['id' => 9], '1.1.1.1', 'x', 'https://u.com')->email === 'u9@ustanomi.com');

// --- Rows / codes ---
$row = pending_escrow_transaction_row('PAYTR', 'USTTX1', 165000);
check('pending row is PENDING and unverified', $row['status'] === 'PENDING' && $row['webhook_verified'] === 0 && $row['provider'] === 'PAYTR');
$threw = false;
try {
    pending_escrow_transaction_row('PAYTR', '', 1);
} catch (InvalidArgumentException $e) {
    $threw = true;
}
check('pending row needs a reference', $threw);
check('failed job code fits request_code(32)', failed_job_request_code(123456789) === 'FAILED-123456789' && strlen(failed_job_request_code(PHP_INT_MAX)) <= 32);
check('split is kurus-exact', checkout_split(165000) === ['commission' => 19800, 'master' => 145200]);
check('split never loses a kurus', array_sum(checkout_split(99999)) === 99999);

// --- Provider code ---
check('fake provider code', payment_provider_code(new FakeGateway()) === 'FAKE');
check('paytr provider code', payment_provider_code(new PaytrGateway('1', 'k', 's')) === 'PAYTR');

// --- K3-3: Failed/expired WORKSHOP payment cleans up snapshotted lead_addresses ---
if (in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    $mem = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
    $mem->sqliteCreateFunction('NOW', static fn(): string => gmdate('Y-m-d H:i:s'), 0);
    $mem->exec("
        CREATE TABLE escrow_transactions (id INTEGER PRIMARY KEY, status TEXT, webhook_verified INTEGER, checkout_key TEXT, payment_url TEXT);
        CREATE TABLE service_requests (id INTEGER PRIMARY KEY, escrow_status TEXT, request_code TEXT, updated_at TEXT);
        CREATE TABLE pro_offers (id INTEGER PRIMARY KEY, state TEXT);
        CREATE TABLE leads (id INTEGER PRIMARY KEY, state TEXT, accepted_offer_id INTEGER, assigned_pro_user_id INTEGER, assigned_job_id TEXT, version INTEGER, service_location TEXT);
        CREATE TABLE lead_addresses (lead_id INTEGER PRIMARY KEY, private_address TEXT);
        INSERT INTO escrow_transactions (id,status,webhook_verified) VALUES (1,'PENDING',0),(2,'PENDING',0);
        INSERT INTO service_requests VALUES (10,'PENDING_PAYMENT','JOB-1','2026-01-01'),(20,'PENDING_PAYMENT','JOB-2','2026-01-01');
        INSERT INTO pro_offers VALUES (100,'ACCEPTED'),(200,'ACCEPTED');
        INSERT INTO leads VALUES (101,'OFFER_ACCEPTED',100,7,'JOB-1',1,'WORKSHOP'),(102,'OFFER_ACCEPTED',200,7,'JOB-2',1,'CUSTOMER');
        INSERT INTO lead_addresses VALUES (101,'Atolye Sk 1'),(102,'Musteri Sk 2');
    ");
    paytr_fail_payment($mem, ['id' => 1], ['id' => 10], ['id' => 101, 'state' => 'OFFER_ACCEPTED', 'accepted_offer_id' => 100, 'service_location' => 'WORKSHOP'], 'FAILED');
    paytr_fail_payment($mem, ['id' => 2], ['id' => 20], ['id' => 102, 'state' => 'OFFER_ACCEPTED', 'accepted_offer_id' => 200, 'service_location' => 'CUSTOMER'], 'EXPIRED');
    check('K3-3 failed WORKSHOP payment removes workshop snapshot from lead_addresses',
        (int)$mem->query('SELECT COUNT(*) FROM lead_addresses WHERE lead_id = 101')->fetchColumn() === 0);
    check('K3-3 failed CUSTOMER payment keeps customer private address in lead_addresses',
        (string)$mem->query('SELECT private_address FROM lead_addresses WHERE lead_id = 102')->fetchColumn() === 'Musteri Sk 2');
}

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
