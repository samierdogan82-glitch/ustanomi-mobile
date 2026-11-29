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

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
