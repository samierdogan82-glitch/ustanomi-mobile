<?php
declare(strict_types=1);

// Never use an existing DB, provider or remote URL.
if (PHP_SAPI !== 'cli' || getenv('USTANOMI_ENV') !== 'test'
    || getenv('USTANOMI_PAYMENT_PROVIDER') !== 'fake' || getenv('USTANOMI_SMS_PROVIDER') !== 'fake'
    || getenv('DB_HOST') !== '127.0.0.1' || !getenv('E2E_TMP')
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))
    || !preg_match('#^http://127\.0\.0\.1:\d+$#D', (string)getenv('E2E_BASE'))) {
    exit(2);
}
require __DIR__ . '/job_clients.php';

$path = '/api/pro_payout_profile.php';
$draft = ['legalName'=>'Test Atölyesi','taxId'=>'1234567890','iban'=>'TR330006100519786457841326'];
$read = static function () use ($pdo, $pro): array {
    $select = $pdo->prepare('SELECT * FROM pro_payout_profiles WHERE user_id=?');
    $select->execute([$pro->id]);
    return $select->fetch(PDO::FETCH_ASSOC) ?: [];
};
$count = static fn(): int => (int)$pdo->query('SELECT COUNT(*) FROM pro_payout_profiles')->fetchColumn();
$consents = static fn(): int => (int)$pdo->query('SELECT COUNT(*) FROM user_consents')->fetchColumn();
$prior = $consents();
$guest = new AppClient($base);
check('guest cannot read', $guest->req('GET',$path)[0] === 401);
check('guest cannot write', $guest->req('POST',$path,$draft)[0] === 401);
$withoutToken = $pro->handle('POST',$path,$draft);
curl_setopt($withoutToken, CURLOPT_HTTPHEADER, ['Content-Type: application/json']);
curl_exec($withoutToken);
check('authenticated POST missing CSRF cannot write', curl_getinfo($withoutToken,CURLINFO_RESPONSE_CODE) === 403 && !$count());
curl_close($withoutToken);
check('customer cannot read', $cust->req('GET',$path)[0] === 403);
check('customer cannot submit', $cust->req('POST',$path,$draft)[0] === 403);
check('GET explicitly empty', $pro->req('GET',$path) === [200,['status'=>'ok','profile'=>null]]);
check('method rejected', $pro->req('PATCH',$path)[0] === 405);
[$code,$json] = $pro->req('POST',$path,['taxId'=>'0','iban'=>'invalid'] + $draft);
check('validation does not write', $code === 400 && isset($json['errors']['taxId'],$json['errors']['iban']) && !$count());
[$code,$json] = $pro->req('POST',$path,['legalName'=>['invalid']] + $draft);
check('typed legalName required', $code === 400 && !$count());
[$code,$json] = $pro->req('POST',$path,$draft + ['user_id'=>$other->id,'provider'=>'PAYTR','status'=>'ACTIVE']);
if (getenv('E2E_EXPECT_UNAVAILABLE') === '1') {
    check('503 with no partial row', $code === 503 && ($json['errorCode'] ?? '') === 'PAYOUT_KEY_MISSING' && !$count());
    exit($fail ? 1 : 0);
}
$profile = $json['profile'] ?? [];
$stored = $read();
check('131 valid synthetic save', $code === 200 && ($json['status'] ?? '') === 'ok'
    && ($profile['ibanLast4'] ?? '') === '1326' && ($profile['ibanMasked'] ?? '') === 'TR33******************1326', (string)$code);
check('server owns status and provider', ($profile['provider'] ?? '') === 'NONE' && ($profile['status'] ?? '') !== 'ACTIVE');
check('private payload never returned', !str_contains(json_encode($json),$draft['iban'])
    && !str_contains(json_encode($json),$draft['taxId']) && !array_diff(array_keys($profile),
        ['legalName','ibanMasked','ibanLast4','provider','status','ready','updatedAt']));
check('stored values protected', $stored && $stored['iban_encrypted'] !== $draft['iban']
    && $stored['tax_id_hash'] !== $draft['taxId']);
check('foreign user_id ignored', $count() === 1 && $other->req('GET',$path.'?user_id='.$pro->id) === [200,['status'=>'ok','profile'=>null]]);
if (!$stored) exit(1);
check('read after save', $pro->req('GET',$path) === [200,$json]);
check('retry after lost response is a no-op', $pro->req('POST',$path,$draft)[0] === 200 && $read() === $stored);
check('provider unavailable to client', !array_intersect(array_keys($profile),['provider_acceptance_ref','sub_merchant_key','iban_encrypted']));

// Simulate an accepted account without invoking any payment integration.
$pdo->prepare("UPDATE pro_payout_profiles SET provider='PAYTR',status='ACTIVE',
    provider_acceptance_ref='synthetic',provider_accepted_at=UTC_TIMESTAMP(),
    sub_merchant_key='test-merchant',transfer_method='BANK_FILE' WHERE user_id=?")->execute([$pro->id]);
$accepted = $read();
$before = $pro->req('GET',$path);
check('synthetic provider accepted', ($before[1]['profile']['status'] ?? '') === 'ACTIVE');
$again = $pro->req('POST',$path,['legalName'=>'  Test   Atölyesi  '] + $draft);
check('retry cannot revoke provider approval', $again === $before && $read() === $accepted);
check('no real funds or payments', !(int)$pdo->query('SELECT COUNT(*) FROM escrow_transactions')->fetchColumn());
$job = job($pdo,$cust->id,$pro->id,'WORK_IN_PROGRESS','M4','retry');
$locked = $read();
[$code,$data] = $pro->req('POST',$path,['taxId'=>'4840847211'] + $draft);
$rejection = [$code,$data];
check('409 transfer lock leaves original intact', $code === 409 && ($data['errorCode'] ?? '') === 'PAYOUT_CHANGE_LOCKED' && $read() === $locked);
[$code,$data] = $pro->req('POST',$path,['legalName'=>'Farklı Test'] + $draft);
check('beneficiary name locked in flight', $code === 409 && $read() === $locked);
$pdo->prepare("UPDATE escrow_transactions SET status='REFUNDED_TO_CUSTOMER' WHERE service_request_id=?")->execute([$job]);
$pdo->prepare("UPDATE service_requests SET escrow_status='REFUNDED' WHERE id=?")->execute([$job]);
$changed = $pro->req('POST',$path,['taxId'=>'4840847211'] + $draft);
$after = $read();
check('real profile change resets prior acceptance', $changed[0] === 200 && ($changed[1]['profile']['status'] ?? '') === 'PROVIDER_PENDING'
    && $after['provider_acceptance_ref'] === null && $after['provider_accepted_at'] === null && $after['transfer_method'] === null);
check('single profile row', $count() === 1);
$notices = $pdo->prepare("SELECT COUNT(*) FROM user_notifications WHERE user_id=? AND title='Ödeme bilgin değiştirildi'");
$notices->execute([$pro->id]);
check('one notification for one change', (int)$notices->fetchColumn() === 1);
$pdo->prepare("UPDATE pro_payout_profiles SET iban_encrypted='test-corrupt' WHERE user_id=?")->execute([$pro->id]);
$broken = $read();
[$err,$problem] = $pro->req('POST',$path,$draft);
check('unreadable stored details fail closed', $err === 503 && ($problem['errorCode'] ?? '') === 'PAYOUT_UNAVAILABLE' && $read() === $broken);
$pdo->prepare('UPDATE pro_payout_profiles SET iban_encrypted=? WHERE user_id=?')->execute([$after['iban_encrypted'],$pro->id]);
$restored = $read();
check('retry with restored fixture', $pro->req('POST',$path,['taxId'=>'4840847211'] + $draft)[0] === 200 && $read() === $restored);
check('rate limit refuses excess write', $pro->req('POST',$path,$draft)[0] === 429 && $read() === $restored);
foreach (['kvkk','hesap-silme','gizlilik','kullanim-kosullari','on-bilgilendirme','mesafeli-sozlesme'] as $slug) {
    $doc = '/legal/'.$slug.'.html';
    $request = curl_init($base.$doc);
    curl_setopt_array($request,[CURLOPT_RETURNTRANSFER=>true,CURLOPT_TIMEOUT=>5,CURLOPT_FOLLOWLOCATION=>false]);
    $page = curl_exec($request);
    check('133/134 static '.$slug, curl_getinfo($request,CURLINFO_RESPONSE_CODE) === 200 && is_string($page)
        && str_contains($page,'<h1') && $page === file_get_contents(__DIR__.'/../../web_preview_local'.$doc));
    curl_close($request);
}
check('reading documents never grants consent', $consents() === $prior);
check('only fixture transaction, no transfer', (int)$pdo->query("SELECT COUNT(*) FROM escrow_transactions WHERE provider='FAKE' AND status='REFUNDED_TO_CUSTOMER'")->fetchColumn() === 1
    && !(int)$pdo->query('SELECT COUNT(*) FROM payout_batches')->fetchColumn());
// The runner owns this disposable directory. Pass no session, raw ID or bank data.
if (!$fail) {
    $sample = json_encode(['accepted'=>$before,'changed'=>$changed,'locked'=>$rejection], JSON_THROW_ON_ERROR);
    if (str_contains($sample, $draft['iban']) || str_contains($sample, $draft['taxId'])
        || str_contains($sample,'test-merchant') || str_contains($sample,'provider_acceptance_ref')) {
        throw new RuntimeException('invalid synthetic sample');
    }
    if (file_put_contents(getenv('E2E_TMP').'/profile-sample.json', $sample) === false) exit(2);
}
exit($fail ? 1 : 0);
