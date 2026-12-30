<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli' || getenv('USTANOMI_ENV') !== 'test' || !getenv('E2E_TMP')
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    exit(1);
}

require_once __DIR__ . '/../../includes/payments/paytr_gateway.php';
$dir = getenv('E2E_TMP');
$pay = static fn (array $override = []) => httpJson($custJar, 'POST', "$baseUrl/api/checkout.php", $override+$checkoutBody, $custHeaders);
file_put_contents("$dir/mock-paytr", 'change');
check('get-token outside locks, changed offer rejected on reread', $pay()['status'] === 409
    && $pdo->query("SELECT state FROM pro_offers WHERE id=$offerId")->fetchColumn() === 'REJECTED');
$pdo->exec("UPDATE pro_offers SET state='PENDING' WHERE id=$offerId");
file_put_contents("$dir/mock-paytr", 'offline');
$first = $pay()['body'];
$again = $pay()['body'];
check('same key returns same pending job and live URL', isset($first['jobId'], $first['paymentUrl'])
    && $again['jobId'] === $first['jobId'] && $again['paymentUrl'] === $first['paymentUrl']
    && count(file("$dir/tokens")) === 2);
if (empty($first['jobId'])) {
    exit(1);
}
check('same key rejects changed price', $pay(['totalKurus'=>165001])['status'] === 409);
$pendingId = (int)$first['jobId'];
$pdo->exec("UPDATE escrow_transactions SET payment_expires_at=UTC_TIMESTAMP()-INTERVAL 1 MINUTE WHERE service_request_id=$pendingId");
$expired = $pay();
check('expired URL withheld, job retained', $expired['status'] === 409 && !isset($expired['body']['paymentUrl'])
    && $expired['body']['jobId'] === $pendingId);
$oid = $pdo->query("SELECT provider_reference FROM escrow_transactions WHERE service_request_id=$pendingId")->fetchColumn();
$callback = static function (string $status, bool $valid = true) use ($baseUrl, $oid): array {
    $seed = (string)getenv('USTANOMI_ID_HASH_KEY');
    $post = ['merchant_oid'=>$oid, 'total_amount'=>'170000', 'status'=>$status,
        'hash'=>$valid ? paytr_callback_hash($oid,$status,'170000',$seed,$seed) : 'bad'];
    $ch = curl_init("$baseUrl/api/payment_webhook_paytr.php");
    curl_setopt_array($ch,[CURLOPT_RETURNTRANSFER=>true, CURLOPT_POSTFIELDS=>http_build_query($post), CURLOPT_TIMEOUT=>10]);
    $body = curl_exec($ch);
    return [curl_getinfo($ch,CURLINFO_RESPONSE_CODE), $body];
};
check('forged signature rejected', $callback('success',false) === [400,'bad hash']);
check('installment inquiry unavailable, HTTP 500 without OK', $callback('success') === [500,'retry']
    && $pdo->query("SELECT status FROM escrow_transactions WHERE service_request_id=$pendingId")->fetchColumn() === 'PENDING');
check('failure callback reopens checkout', $callback('failed') === [200,'OK']);
// Saturate only the anonymous callback bucket in this disposable database.
foreach ([0,60] as $delta) {
    $pdo->prepare("INSERT INTO rate_limits (bucket,subject,window_start,hits)
        VALUES ('payment_webhook_paytr','ip:127.0.0.1',FROM_UNIXTIME(?),240)
        ON DUPLICATE KEY UPDATE hits=240")->execute([intdiv(time(),60)*60+$delta]);
}
check('rate limited webhook does not acknowledge', $callback('success',false)[0] === 429);
unlink("$dir/mock-paytr");
