<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli' || getenv('USTANOMI_ENV') !== 'test' || !getenv('E2E_TMP')
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))
    || !preg_match('#^http://127\.0\.0\.1:\d+$#D', (string)getenv('E2E_SECOND'))) {
    exit(2);
}
require __DIR__ . '/job_clients.php';
$submit = '/api/report_content.php';
$lookup = '/api/report_status.php';
$body = ['targetType'=>'PROFILE', 'targetId'=>$pro->id, 'reasonCode'=>'OTHER', 'details'=>'Synthetic media report'];
$guest = new AppClient($base);
check('no GET', $guest->req('GET', $lookup)[0] === 405);
check('csrf required', $guest->req('POST', $lookup, ['number'=>'BG-1'])[0] === 403);
$guest->fetchCsrf();
check('authentication required', $guest->req('POST', $lookup, ['number'=>'BG-1'])[0] === 401);
check('no self reporting', $pro->req('POST', $submit, $body)[0] === 400);
check('no bool target', $cust->req('POST', $submit, ['targetId'=>true]+$body)[0] === 400);
check('no array details', $cust->req('POST', $submit, ['details'=>[]]+$body)[0] === 400);
check('no refund jobs', $cust->req('POST', $submit, ['targetType'=>'SERVICE_REQUEST']+$body)[0] === 400);
check('invalid number', $cust->req('POST', $lookup, ['number'=>['BG-1']])[0] === 400);

// Two separate session cookies and PHP processes, one reporter.
$second = new AppClient((string)getenv('E2E_SECOND'));
$second->login($phones[0], $otp);
$multi = curl_multi_init();
$handles = [$cust->handle('POST', $submit, $body), $second->handle('POST', $submit, $body)];
foreach ($handles as $h) {
    curl_multi_add_handle($multi, $h);
}
do {
    $result = curl_multi_exec($multi, $running);
    if ($running) {
        curl_multi_select($multi, 0.5);
    }
} while ($running && $result === CURLM_OK);
$codes = $ids = [];
foreach ($handles as $h) {
    $codes[] = curl_getinfo($h, CURLINFO_RESPONSE_CODE);
    $ids[] = json_decode((string)curl_multi_getcontent($h), true)['reportId'] ?? 0;
    curl_multi_remove_handle($multi, $h);
}
curl_multi_close($multi);
sort($codes);
check('one creation and one duplicate', $codes === [200,201] && $ids[0] > 0 && $ids[0] === $ids[1], implode(',', $codes));
check('one queue row', (int)$pdo->query("SELECT COUNT(*) FROM moderation_reports")->fetchColumn() === 1);
$receipt = (int)$ids[0];
$request = ['number'=>"BG-$receipt"];
$expected = ['status'=>'ok'] + $request;
check('only public fields', $cust->req('POST', $lookup, $request) === [200,$expected+['state'=>'PENDING']]);
$missing = $other->req('POST', $lookup, ['number'=>'BG-999999']);
check('foreign and absent indistinguishable', $missing[0] === 404
    && $other->req('POST', $lookup, $request+['reporter_user_id'=>$cust->id]) === $missing
    && $pro->req('POST', $lookup, $request) === $missing);
[$code, $again] = $cust->req('POST', $submit, ['details'=>'Changed text']+$body);
check('retry retains id and original details', $code === 200 && ($again['duplicate'] ?? false)
    && ($again['reportId'] ?? 0) === $receipt && $pdo->query('SELECT details FROM moderation_reports')->fetchColumn() === $body['details']);

require __DIR__ . '/money_admins.php';
$decision = ['action'=>'act','report_id'=>$receipt,'decision'=>'dismiss'];
$api('A', $decision, 403, true, 'moderation');
$api('S1', $decision, 200, true, 'moderation');
check('decision visible without admin notes', $cust->req('POST', $lookup, $request) === [200,$expected+['state'=>'NO_ACTION']]);
[$code, $new] = $cust->req('POST', $submit, $body);
$newId = (int)($new['reportId'] ?? 0);
check('closed does not block a new issue', $code === 201 && $newId > $receipt);
$api('S1', ['action'=>'act','report_id'=>$newId,'decision'=>'warn'], 200, true, 'moderation');
check('sanction is private', $cust->req('POST', $lookup, ['number'=>"BG-$newId"]) ===
    [200,['status'=>'ok','number'=>"BG-$newId",'state'=>'ACTION_TAKEN']]);
check('no financial record', (int)$pdo->query('SELECT COUNT(*) FROM escrow_transactions')->fetchColumn() === 0);
exit($fail ? 1 : 0);
