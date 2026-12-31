<?php
declare(strict_types=1);

if (!isset($prepare, $cust, $pro, $other, $second) || getenv('USTANOMI_ENV') !== 'test') {
    exit(2);
}

// The open lead from the pilot was cancelled through the owner's API.
$cancelled = ['leadId'=>$open['leadId'], 'offerId'=>$plain['offer']['offerId'],
    'subMerchantId'=>$plain['offer']['subMerchantId'], 'idempotencyKey'=>bin2hex(random_bytes(12))] + $checkout;
call_api($cust, 'checkout', $cancelled, 409);
$closed = $prepare($cust, 3600);
$pdo->prepare('UPDATE leads SET expires_at=UTC_TIMESTAMP() WHERE id=?')->execute([$closed['leadId']]);
call_api($cust, 'checkout', $closed, 409);
foreach ([$cancelled['leadId']=>'CANCELLED', $closed['leadId']=>'EXPIRED'] as $closedId=>$expected) {
    [$status, $result] = $cust->req('GET', '/api/pro_offers.php?leadId=' . $closedId);
    step('T09 closed lead visible as ' . $expected, $status === 200 && $result['leadState'] === $expected
        && (int)$pdo->query("SELECT COUNT(*) FROM ledger_transactions WHERE lead_id=$closedId")->fetchColumn() === 0);
}
$pay = $prepare($cust, 5 * 3600);
$id = $pay['offerId'];
$lid = $pay['leadId'];
$readOffer = static function () use ($cust, $lid, $id): array {
    [$code, $data] = $cust->req('GET', '/api/pro_offers.php?leadId=' . $lid);
    step('X09 customer offer list', $code === 200);
    return array_column($data['offers'], null, 'offerId')[$id];
};
$view = $readOffer();
$initialQuote = $view['quote'];
[$mineCode, $mine] = $pro->req('GET', '/api/pro_offers.php?mine=1');
$mineView = array_column($mine['offers'], null, 'offerId')[$id];
step('X09-4 offer projections omit customer identity', $mineCode === 200 && is_array($mineView)
    && !array_intersect(['customerId', 'direct'], array_keys($mineView + $view)));
step('X09 version and integer total match the list response', $view['offerVersion'] === $pay['offerVersion']
    && $view['totalKurus'] === $pay['totalKurus']);
step('T09 exact breakdown and validity', $initialQuote['version'] === 1 && $initialQuote['totalKurus'] === 250000
    && $initialQuote['laborKurus'] === 235000 && $initialQuote['travelKurus'] === 15000
    && $initialQuote['validUntil'] > time() && $initialQuote['slotStart'] === $startAt + 5 * 3600);
foreach ([['taxKurus'=>-1], ['materialKurus'=>1.5], ['totalKurus'=>1], ['validHours'=>0],
          ['exclusions'=>''], ['kind'=>'UNKNOWN']] as $invalid) {
    call_api($other, 'pro_offers', $invalid + ['leadId'=>$lid] + $bid, 400);
}
$missing = $pay;
unset($missing['offerVersion']);
call_api($cust, 'checkout', $missing, 409);
call_api($cust, 'checkout', ['totalKurus'=>'250000'] + $pay, 409);
$pdo->exec("UPDATE offer_versions SET valid_until=UTC_TIMESTAMP() WHERE offer_id=$id");
call_api($cust, 'checkout', $pay, 409);
$pdo->exec("UPDATE offer_versions SET valid_until=UTC_TIMESTAMP()+INTERVAL 1 HOUR,kind='ESTIMATE' WHERE offer_id=$id");
call_api($cust, 'checkout', $pay, 409);
$pdo->exec("UPDATE offer_versions SET kind='FINAL' WHERE offer_id=$id");
step('T09 expired and estimated prices produce no charge',
    (int)$pdo->query("SELECT COUNT(*) FROM ledger_transactions WHERE lead_id=$lid")->fetchColumn() === 0);

$msg = call_api($cust, 'dm_chat_escrow', ['recipientUserId'=>$pro->id, 'messageBody'=>'Ek raf için 500 TL ekleyelim.'], 201);
foreach ([1,2] as $visit) {
    [$status, $thread] = $pro->req('GET', '/api/dm_chat_escrow.php?threadCode=' . $msg['threadCode']);
    step('T11 same conversation on return', $status === 200 && count($thread['messages']) === 1);
}
step('T11 chat alone does not change price', $readOffer()['quote']['totalKurus'] === 250000);
$revision = ['leadId'=>$lid, 'offerId'=>$id, 'baseVersion'=>1, 'version'=>2, 'totalKurus'=>300000];
$proposal = ['action'=>'propose', 'materialKurus'=>40000, 'taxKurus'=>10000,
    'exclusions'=>'Boya 05321234567', 'changeNote'=>'Ek raf ve montaj 05321234567', 'messageId'=>(int)$msg['messageId']] + $revision + $bid;
unset($proposal['priceTl']);
call_api($other, 'offer_revision', $proposal, 404);
call_api($pro, 'offer_revision', ['messageId'=>-1] + $proposal, 400);
call_api($pro, 'offer_revision', $proposal);
call_api($pro, 'offer_revision', $proposal, 409);
$approve = ['action'=>'approve'] + $revision;
call_api($second, 'offer_revision', $approve, 404);
call_api($pro, 'offer_revision', $approve, 404);
call_api($cust, 'offer_revision', ['totalKurus'=>250000] + $approve, 409);
call_api($cust, 'checkout', $pay, 409);
$pending = $readOffer();
$stored = $pdo->query("SELECT exclusions, change_note FROM offer_versions WHERE offer_id=$id AND revision=2")->fetch();
step('X09-3 both revision fields masked in DB and JSON', $stored['exclusions'] === 'Boya 0532123****'
    && $stored['change_note'] === 'Ek raf ve montaj 0532123****'
    && $pending['proposal']['exclusions'] === $stored['exclusions']
    && $pending['proposal']['changeNote'] === $stored['change_note']);
step('T11 pending difference shown separately', $pending['quote']['totalKurus'] === 250000
    && $pending['proposal']['totalKurus'] - $pending['quote']['totalKurus'] === 50000);
call_api($cust, 'offer_revision', ['action'=>'decline'] + $revision);
call_api($cust, 'offer_revision', $approve, 409);
$rejected = $readOffer();
step('T11 decline retains 2500 TL', $rejected['quote']['totalKurus'] === 250000
    && $rejected['versions'][1]['status'] === 'DECLINED' && !isset($rejected['proposal']));
call_api($pro, 'offer_revision', ['version'=>3] + $proposal);
call_api($cust, 'offer_revision', $approve, 409);
call_api($cust, 'offer_revision', ['version'=>3] + $approve);
$approved = $readOffer();
$events = $pdo->query("SELECT action,metadata_json FROM security_audit_logs
    WHERE target_type='PRO_OFFER' AND target_id='$id' AND action LIKE 'OFFER_REVISION_%' ORDER BY id")->fetchAll();
step('X09-2 audit covers committed decisions only, without text', array_column($events,'action') === [
    'OFFER_REVISION_PROPOSE','OFFER_REVISION_DECLINE','OFFER_REVISION_PROPOSE','OFFER_REVISION_APPROVE']
    && !str_contains(json_encode($events), 'Ek raf') && json_decode($events[3]['metadata_json'],true)['version'] === 3);
$notices = $pdo->query("SELECT user_id FROM user_notifications
    WHERE deep_link IN ('/requests/$lid/offers','/requests/$lid/offer') AND title LIKE 'Fiyat değişikliği %' ORDER BY id")
    ->fetchAll(PDO::FETCH_COLUMN);
step('X09-2 only counterpart notified once per revision event',
    array_map('intval', $notices) === [$cust->id, $pro->id, $cust->id, $pro->id]);
step('T11 approval sets 3000 TL and preserves original', $approved['quote']['version'] === 3
    && $approved['quote']['totalKurus'] === 300000 && $approved['versions'][0]['status'] === 'REPLACED'
    && $approved['versions'][0]['totalKurus'] === 250000);
call_api($cust, 'checkout', $pay, 409);
call_api($cust, 'checkout', ['totalKurus'=>300000] + $pay, 409);
call_api($cust, 'checkout', ['offerVersion'=>3] + $pay, 409);
$final = ['offerVersion'=>3, 'totalKurus'=>300000] + $pay;
$paid = call_api($cust, 'checkout', $final);
$retry = call_api($cust, 'checkout', $final);
call_api($cust, 'checkout', $pay, 409);
$snapshot = json_decode($pdo->query("SELECT snapshot_json FROM checkout_agreements WHERE offer_id=$id")->fetchColumn(), true);
step('T11 exact payment, replay and approved snapshot', $paid['totalKurus'] === 300000 && $retry['offerVersion'] === 3
    && $retry['transactionId'] === $paid['transactionId'] && $snapshot['offer']['quote']['version'] === 3
    && array_column($snapshot['offer']['approvedChanges'], 'version') === [3]);
call_api($pro, 'offer_revision', ['version'=>4,'baseVersion'=>3] + $proposal, 409);

// Use the other customer for this independent race. The previous customer can
// already have exhausted the real checkout limit (20/min) in the X09 cases.
$first = $prepare($second, 6 * 3600);
$raceLead = $first['leadId'];
$alt = call_api($other, 'pro_offers', ['leadId'=>$raceLead] + $bid, 201)['offer'];
$another = ['offerId'=>$alt['offerId'],'subMerchantId'=>$alt['subMerchantId'],
    'idempotencyKey'=>bin2hex(random_bytes(12))] + $first;
$device = new AppClient($base); // $second already uses E2E_SECOND.
$device->login($phones[3], $otp);
step('T10 independent sessions same customer', $device->id === $second->id);
$requests = [$second->handle('POST','/api/checkout.php',$first), $device->handle('POST','/api/checkout.php',$another)];
$multi = curl_multi_init();
foreach ($requests as $request) {
    curl_multi_add_handle($multi, $request);
}
do {
    $result = curl_multi_exec($multi, $active);
    if ($active) {
        curl_multi_select($multi, 0.2);
    }
} while ($active && $result === CURLM_OK);
$codes = array_map(fn ($h) => curl_getinfo($h, CURLINFO_RESPONSE_CODE), $requests);
curl_multi_close($multi);
sort($codes);
foreach ([$second, $device] as $client) {
    [$code, $view] = $client->req('GET', '/api/pro_offers.php?leadId=' . $raceLead);
    $winners = array_filter($view['offers'], fn ($o) => $o['state'] === 'ACCEPTED');
    step('T10 both devices see the same winner', $code === 200 && count($winners) === 1
        && (int)current($winners)['offerId'] === (int)$pdo->query("SELECT accepted_offer_id FROM leads WHERE id=$raceLead")->fetchColumn());
}
step('T10 two offers one winner', $codes === [200,409]
    && (int)$pdo->query("SELECT COUNT(*) FROM pro_offers WHERE lead_id=$raceLead AND state='ACCEPTED'")->fetchColumn() === 1
    && (int)$pdo->query("SELECT COUNT(*) FROM pro_offers WHERE lead_id=$raceLead AND state='REJECTED'")->fetchColumn() === 1);
step('T10 one active payment', (int)$pdo->query("SELECT COUNT(*) FROM ledger_transactions WHERE lead_id=$raceLead")->fetchColumn() === 1
    && (int)$pdo->query("SELECT COUNT(*) FROM checkout_agreements a JOIN escrow_transactions t ON a.service_request_id=t.service_request_id
        WHERE a.lead_id=$raceLead AND t.status='HELD'")->fetchColumn() === 1);
