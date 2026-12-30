<?php
declare(strict_types=1);

// Run: php tests/php/checkout_intent_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/payments/checkout_intent.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Pure decision: two-stage checkout (docs/ROADMAP.md:726) ---
check('no redirect needed -> funds counted as held immediately',
    checkout_escrow_status_for_intent(false) === 'FUNDS_HELD_IN_POOL');
check('3DS redirect required -> job waits at PENDING_PAYMENT',
    checkout_escrow_status_for_intent(true) === 'PENDING_PAYMENT');

// --- api/checkout.php must actually ask the gateway and branch on the answer ---
$checkout = (string)file_get_contents(__DIR__ . '/../../api/checkout.php');
check('checkout.php exists', $checkout !== '');
check('checkout.php starts the charge through the gateway', str_contains($checkout, 'payment_gateway_from_env()'));
check('checkout.php asks initializeCheckout for the intent', str_contains($checkout, '->initializeCheckout('));
check('checkout.php uses the pure decision for the job status', str_contains($checkout, 'checkout_escrow_status_for_intent($intent->requiresAction)'));
check('checkout.php branches on requiresAction before writing the ledger',
    strpos($checkout, 'if ($intent->requiresAction) {') < strpos($checkout, '// 6. Insert ledger transaction'));
check('checkout.php returns paymentUrl when a redirect is required', str_contains($checkout, "'paymentUrl'"));
check('paymentUrl is not HTML-escaped (webview URL, & must stay &)', str_contains($checkout, "'paymentUrl'     => (string)\$intent->paymentUrl") && !str_contains($checkout, 'e((string)$intent->paymentUrl)'));

// --- G2 (docs/s0-durum.md): the single-stage path must write an
// escrow_transactions HELD row in the SAME transaction as the ledger
// insert, before the commit that follows it, so admin refund always has a
// provider_reference to act on. ---
$ledgerInsertPos = strpos($checkout, '// 6. Insert ledger transaction');
// Last occurrence: the requiresAction branch writes a PENDING row earlier (PayTR).
$escrowTxInsertPos = strrpos($checkout, 'INSERT INTO escrow_transactions');
check('checkout.php (G2) writes the escrow_transactions row', $escrowTxInsertPos !== false);
check('checkout.php (G2) writes it after the ledger insert', $ledgerInsertPos !== false && $escrowTxInsertPos > $ledgerInsertPos);
if ($escrowTxInsertPos !== false) {
    $commitAfterPos = strpos($checkout, '$pdo->commit();', $escrowTxInsertPos);
    check('checkout.php (G2) commits only after the escrow_transactions insert', $commitAfterPos !== false);
    check('checkout.php (G2) uses escrow_transaction_row() to build the row', str_contains($checkout, 'escrow_transaction_row($intent->providerReference, $totalKurus)'));
}

// --- escrow_transaction_row(): pure, no DB (docs/s0-durum.md G2) ---
check('escrow_transaction_row throws on a non-positive amount', (function (): bool {
    try {
        escrow_transaction_row('FAKE-PAY-x', 0);
        return false;
    } catch (InvalidArgumentException $e) {
        return true;
    }
})());
check('escrow_transaction_row throws on an empty reference', (function (): bool {
    try {
        escrow_transaction_row('', 100);
        return false;
    } catch (InvalidArgumentException $e) {
        return true;
    }
})());
$row = escrow_transaction_row('FAKE-PAY-UST-TX-TEST', 165000);
check('escrow_transaction_row provider is FAKE (only gateway implemented today)', $row['provider'] === 'FAKE');
check('escrow_transaction_row keeps the provider reference', $row['provider_reference'] === 'FAKE-PAY-UST-TX-TEST');
check('escrow_transaction_row truncates the reference to the column width (120)',
    mb_strlen(escrow_transaction_row(str_repeat('X', 200), 100)['provider_reference']) === 120);
check('escrow_transaction_row amount is the exact kuruş figure', $row['amount_cents'] === 165000);
check('escrow_transaction_row starts HELD', $row['status'] === 'HELD');
check('escrow_transaction_row is not webhook-verified (checkout wrote it directly)', $row['webhook_verified'] === 0);

// --- escrow_transactions.provider enum must allow 'FAKE' (migration, not yet applied to any DB) ---
$migration = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_11_30_escrow_transactions_fake_provider.sql');
check('provider-enum migration file exists', $migration !== '');
check('provider-enum migration adds FAKE', str_contains($migration, "ENUM('PAYTR', 'IYZICO', 'FAKE')"));
$schema = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
check('schema.sql mirrors the FAKE provider value', str_contains($schema, "provider ENUM('PAYTR', 'IYZICO', 'FAKE') NOT NULL"));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
