<?php

declare(strict_types=1);

// Run: php tests/php/paytr_gateway_test.php   (exit code 1 on failure)
// Expected hashes were computed independently with Python hmac/hashlib from
// the formulas on dev.paytr.com (iframe-api-1/2-adim, iade-api, durum-sorgu).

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

const K = 'testkey123';
const S = 'testsalt456';
const MID = '100200';
const OID = 'USTTX20261201AB12';

// --- Pure helpers ---
check('merchant_oid strips dashes', paytr_merchant_oid('UST-TX-20261201-AB12') === OID);
check('merchant_oid max 64', strlen(paytr_merchant_oid(str_repeat('A1-', 40))) === 64);
check('kurus to decimal', paytr_kurus_to_decimal(165000) === '1650.00');
check('kurus to decimal pads', paytr_kurus_to_decimal(1005) === '10.05');
check('kurus to decimal small', paytr_kurus_to_decimal(7) === '0.07');
check('placeholder email', checkout_placeholder_email(7) === 'u7@ustanomi.com');

// --- Callback hash: oid . salt . status . total_amount ---
$cbHash = 'f3w5Gn3QvpXnhotNYTS5f97ObRd+Nkd32SZksXmRTug=';
check('callback hash matches reference', paytr_callback_hash(OID, 'success', '165000', S, K) === $cbHash);
$post = ['merchant_oid' => OID, 'status' => 'success', 'total_amount' => '165000', 'hash' => $cbHash];
check('callback verifies', paytr_verify_callback($post, S, K));
foreach (['1.00', '-1', '2e3', '123garbage', '10000000000000000'] as $bad) {
    $badForm = ['total_amount'=>$bad, 'hash'=>paytr_callback_hash(OID, 'success', $bad, S, K)] + $post;
    check('malformed signed callback amount rejected', !paytr_verify_callback($badForm, S, K));
}
check('array field rejected', !paytr_verify_callback(['total_amount'=>['100']] + $post, S, K));
check('tampered amount rejected', !paytr_verify_callback(['total_amount' => '1'] + $post, S, K));
check('tampered status rejected', !paytr_verify_callback(['status' => 'failed'] + $post, S, K));
check('missing hash rejected', !paytr_verify_callback(['hash' => ''] + $post, S, K));
check('empty secret rejected', !paytr_verify_callback($post, '', ''));

// --- Gateway with a recording fake transport ---
$calls = [];
$reply = '';
$transport = static function (string $url, array $fields) use (&$calls, &$reply): ?string {
    $calls[] = ['url' => $url, 'fields' => $fields];
    return $reply;
};
$gw = new PaytrGateway(MID, K, S, true, $transport);

check('verifyWebhookSignature reads form body', $gw->verifyWebhookSignature(http_build_query($post), []));
check('verifyWebhookSignature rejects json body', !$gw->verifyWebhookSignature((string)json_encode($post), []));

$buyer = new CheckoutBuyer('85.34.1.2', 'u7@ustanomi.com', 'Ali Veli', '05551112233', 'Istanbul', 'https://ustanomi.com/odeme/ok', 'https://ustanomi.com/odeme/hata', 'Boya badana');
$req = $gw->buildTokenRequest(OID, 165000, $buyer);
check('basket encodes title, decimal price, qty', $req['user_basket'] === 'W1siQm95YSBiYWRhbmEiLCIxNjUwLjAwIiwxXV0=');
check('token hash matches reference', $req['paytr_token'] === 'kUbtm8YF7bJSPdYkGrIxmwRArxwyi4xboq1O8qDSp0Y=');
check('amount sent in kurus', $req['payment_amount'] === '165000');
check('test mode on by default', $req['test_mode'] === '1');
check('no secret in request', !in_array(K, $req, true) && !in_array(S, $req, true));

check('checkout without buyer fails closed', $gw->initializeCheckout('UST-TX-1', 100)->error === 'PAYTR_BUYER_REQUIRED');

$reply = '{"status":"success","token":"abc123"}';
$intent = $gw->initializeCheckout('UST-TX-20261201-AB12', 165000, $buyer);
check('checkout requires 3DS', $intent->ok && $intent->requiresAction);
check('provider reference is merchant_oid', $intent->providerReference === OID);
check('payment url is iframe url', $intent->paymentUrl === 'https://www.paytr.com/odeme/guvenli/abc123');
check('token endpoint called', end($calls)['url'] === PAYTR_TOKEN_URL);

$reply = '{"status":"failed","reason":"Zorunlu alan degeri gecersiz: merchant_id"}';
$bad = $gw->initializeCheckout('UST-TX-2', 100, $buyer);
check('token failure is a failure intent', !$bad->ok && str_contains((string)$bad->error, 'merchant_id'));
$reply = 'not json';
check('garbage reply is a failure intent', !$gw->initializeCheckout('UST-TX-3', 100, $buyer)->ok);

// --- Refund: decimal TL, hash id . oid . amount ---
$reply = '{"status":"success","merchant_oid":"' . OID . '","return_amount":"1650.00"}';
$refund = $gw->refund(OID, 165000);
$last = end($calls)['fields'];
check('refund ok', $refund->ok);
check('refund amount is decimal TL', $last['return_amount'] === '1650.00');
check('refund hash matches reference', $last['paytr_token'] === 'oJ8vRMsKpUL25I+BQgwMEKWpbNBEVdYeKD/K0LaGwOI=');
$reply = '{"status":"error","err_no":"006","err_msg":"Toplam iade tutari odeme tutarindan fazla olamaz"}';
check('refund error is a failure', !$gw->refund(OID, 999999)->ok);
check('zero refund rejected without a call', !$gw->refund(OID, 0)->ok);

// --- Status inquiry: hash id . oid ---
$reply = '{"status":"success","payment_amount":"1650"}';
check('status success is HELD', $gw->retrieveStatus(OID) === 'HELD');
check('status hash matches reference', end($calls)['fields']['paytr_token'] === 'FZ+8AiS4OcAjxeridFqieT9lPrSY69vgCgqXHY7kcWQ=');
$reply = '{"status":"error","err_no":"004","err_msg":"merchant_oid ile basarili odeme bulunamadi"}';
check('status not found is null', $gw->retrieveStatus(OID) === null);
$reply = '';
check('status transport failure is ERROR', $gw->retrieveStatus(OID) === 'ERROR');

// A failed query or an unrelated return never authorizes a second refund.
$order = ['status'=>'success','merchant_oid'=>OID,'currency'=>'TL','test_mode'=>'1','payment_total'=>'1650.00'];
$matching = ['reference_no'=>'USTREF7','return_amount'=>'500.00'];
foreach ([[], ['returns'=>null], ['returns'=>[$matching,$matching]],
    ['returns'=>[['reference_no'=>'USTREF8']+$matching]], ['returns'=>[['return_amount'=>'499.99']+$matching]],
    ['currency'=>'EUR','returns'=>[]], ['merchant_oid'=>'OTHER','returns'=>[]], ['test_mode'=>'0','returns'=>[]]] as $bad) {
    $reply = json_encode($bad+$order);
    try {
        $gw->refundStatus(OID,50000,'USTREF7',165000,false);
        check('ambiguous refund status blocked',false);
    } catch (RuntimeException $e) {
        check('ambiguous refund status blocked',str_starts_with($e->getMessage(),'REFUND_STATUS_'));
    }
}
$reply = json_encode($order+['returns'=>[$matching]]);
check('confirmed refund matched by reference and amount', $gw->refundStatus(OID,50000,'USTREF7',165000,false)==='USTREF7');
$reply = json_encode($order+['returns'=>[['return_ref_num'=>'R123','return_amount'=>'500.00']]]);
check('one unnumbered legacy approval matched to provider number', $gw->refundStatus(OID,50000,'USTREF7',165000,true)==='R123');

// --- Factory / env ---
putenv('PAYTR_MERCHANT_ID');
putenv('PAYTR_MERCHANT_KEY');
putenv('PAYTR_MERCHANT_SALT');
$threw = false;
try {
    payment_gateway_from_env('paytr');
} catch (RuntimeException $e) {
    $threw = true;
}
check('paytr without credentials throws', $threw);
putenv('PAYTR_MERCHANT_ID=' . MID);
putenv('PAYTR_MERCHANT_KEY=' . K);
putenv('PAYTR_MERCHANT_SALT=' . S);
check('paytr with credentials selected', payment_gateway_from_env('paytr') instanceof PaytrGateway);
putenv('PAYTR_TEST_MODE=0');
check('live mode only when PAYTR_TEST_MODE=0', PaytrGateway::fromEnv()->buildTokenRequest(OID, 100, $buyer)['test_mode'] === '0');
putenv('PAYTR_TEST_MODE=false');
check('any other value stays test mode', PaytrGateway::fromEnv()->buildTokenRequest(OID, 100, $buyer)['test_mode'] === '1');
putenv('PAYTR_TEST_MODE');
putenv('PAYTR_MERCHANT_ID');
putenv('PAYTR_MERCHANT_KEY');
putenv('PAYTR_MERCHANT_SALT');

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
