<?php

declare(strict_types=1);

// Run: php tests/php/checkout_guards_test.php   (exit code 1 on failure)
// Acceptance and bidding guards that keep money from getting stuck.

require_once __DIR__ . '/../../includes/payout.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$checkout = (string)file_get_contents(__DIR__ . '/../../api/checkout.php');
$payoutAt = strpos($checkout, 'payout_ready($payoutStmt->fetch()');
$gatewayAt = strpos($checkout, '$gateway->initializeCheckout(');
check('checkout re-checks the pro payout profile', $payoutAt !== false);
check('payout check happens before the provider is asked to charge', $payoutAt !== false && $gatewayAt !== false && $payoutAt < $gatewayAt);
check('payout check reads the offer owner, not the payer',
    str_contains($checkout, "\$payoutStmt->execute([':id' => (int)\$offer['pro_user_id']]);"));
check('a not-ready profile blocks acceptance', !payout_ready(null) && !payout_ready(['status' => 'PROVIDER_PENDING']));
check('a ready profile passes', payout_ready(['status' => 'READY']));

$offers = (string)file_get_contents(__DIR__ . '/../../api/pro_offers.php');
check('offers have a 10 TL floor', str_contains($offers, 'const PRO_OFFER_MIN_KURUS = 1000;')
    && str_contains($offers, 'if ($priceKurus < PRO_OFFER_MIN_KURUS) {'));
$app = (string)file_get_contents(__DIR__ . '/../../flutter_app/lib/features/requests/offer_models.dart');
check('the app uses the same floor', str_contains($app, 'const int kMinOfferKurus = 1000;'));

echo $failures === 0 ? "\nALL PASS\n" : "\n$failures FAILURE(S)\n";
exit($failures === 0 ? 0 : 1);
