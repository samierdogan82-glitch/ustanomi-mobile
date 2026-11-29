<?php
declare(strict_types=1);

// Run: php tests/php/payment_gateway_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/payments/gateway_factory.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Factory: fail-closed unless explicitly opted in (ALLOW_FAKE_GATEWAY=1)
// — see tests/php/gateway_factory_guard_test.php for the full matrix.
function throws_runtime_exception(callable $fn): bool
{
    try {
        $fn();
        return false;
    } catch (RuntimeException $e) {
        return true;
    }
}
check('empty provider throws without ALLOW_FAKE_GATEWAY', throws_runtime_exception(static fn() => payment_gateway_from_env('')));
check('unknown provider throws even with ALLOW_FAKE_GATEWAY=1', (static function (): bool {
    putenv('ALLOW_FAKE_GATEWAY=1');
    $threw = throws_runtime_exception(static fn() => payment_gateway_from_env('bogus'));
    putenv('ALLOW_FAKE_GATEWAY');
    return $threw;
})());
check('explicit fake + ALLOW_FAKE_GATEWAY=1 selects fake', (static function (): bool {
    putenv('ALLOW_FAKE_GATEWAY=1');
    $isFake = payment_gateway_from_env('fake') instanceof FakeGateway;
    putenv('ALLOW_FAKE_GATEWAY');
    return $isFake;
})());

// --- FakeGateway: checkout is always immediate (no 3DS redirect) ---
FakeGateway::reset();
$gateway = new FakeGateway();
$intent = $gateway->initializeCheckout('UST-TX-TEST', 165000);
check('fake checkout succeeds', $intent->ok === true);
check('fake checkout needs no redirect', $intent->requiresAction === false);
check('fake checkout has no payment url', $intent->paymentUrl === null);
check('fake checkout reference is traceable', str_starts_with($intent->providerReference, 'FAKE-PAY-UST-TX-TEST'));
check('fake checkout recorded', FakeGateway::checkouts() === [
    ['transactionId' => 'UST-TX-TEST', 'amountKurus' => 165000],
]);

check('fake retrieveStatus reports held for its own reference', $gateway->retrieveStatus($intent->providerReference) === 'HELD');
check('fake retrieveStatus is null for an unknown reference', $gateway->retrieveStatus('something-else') === null);

// --- FakeGateway: refund always succeeds and is traceable ---
$refund = $gateway->refund($intent->providerReference, 50000);
check('fake refund succeeds', $refund->ok === true);
check('fake refund reference is non-empty', ($refund->refundReference ?? '') !== '');
check('fake refund recorded', FakeGateway::refunds() === [
    ['providerReference' => $intent->providerReference, 'kurus' => 50000],
]);
FakeGateway::reset();
check('reset clears checkouts', FakeGateway::checkouts() === []);
check('reset clears refunds', FakeGateway::refunds() === []);

// --- FakeGateway: webhook signature reuses the existing HMAC scheme (no new format) ---
$secret = 'test-secret';
$body = '{"service_request_id":1}';
$sig = base64_encode(hash_hmac('sha256', $body, $secret, true));
putenv("ESCROW_WEBHOOK_SECRET=$secret");
check('fake webhook signature matches verify_webhook_hmac',
    $gateway->verifyWebhookSignature($body, ['HTTP_X_WEBHOOK_SIGNATURE' => $sig])
        === verify_webhook_hmac($body, $secret, $sig));
check('fake webhook signature rejects a wrong one',
    !$gateway->verifyWebhookSignature($body, ['HTTP_X_WEBHOOK_SIGNATURE' => 'bogus']));
putenv('ESCROW_WEBHOOK_SECRET');

// --- payment_webhook.php must verify through the gateway, not call verify_webhook_hmac() itself ---
$webhook = (string)file_get_contents(__DIR__ . '/../../api/payment_webhook.php');
check('payment_webhook.php exists', $webhook !== '');
check('payment_webhook.php verifies through the gateway', str_contains($webhook, '->verifyWebhookSignature('));
check('payment_webhook.php no longer calls verify_webhook_hmac directly', !str_contains($webhook, 'verify_webhook_hmac('));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
