<?php
declare(strict_types=1);
if (!isset($draft, $cust, $pro, $other, $startAt) || getenv('USTANOMI_ENV') !== 'test') {
    exit(2);
}
$second = new AppClient((string)getenv('E2E_SECOND'));
$second->login($phones[3], $otp);
$pdo->prepare("UPDATE users SET role='CUSTOMER' WHERE id=?")->execute([$second->id]);
$search = static function (AppClient $who, int $lead, string $extra=''): array {
    [$code,$result] = $who->req('GET', '/api/leads.php?leadId='.$lead.$extra);
    step('X08 lead lookup', $code === 200 && is_array($result['leads']));
    return $result['leads'];
};
foreach ([['district'=>'Kadıköy'],['slotStart'=>$startAt+3600],['slotEnd'=>time()-1],
          ['budgetKurus'=>-1],['budgetKurus'=>15.5],['privateAddress'=>''],
          ['details'=>'İş için ' . $draft['privateAddress']]] as $invalid) {
    $invalidResponse = call_api($cust,'leads',$invalid+$draft,400);
    step('X08 invalid schedule rejected',$invalidResponse['errorCode']==='INVALID_SCHEDULE');
}
$retry = ['clientRequestId'=>'X08-retry-' . bin2hex(random_bytes(6))] + $draft;
$initial = call_api($cust, 'leads', $retry, 201)['lead'];
$again = call_api($cust, 'leads', $retry);
step('X08 retry keeps a single private address', $again['duplicate'] && $initial['leadId'] === $again['lead']['leadId']
    && (int)$pdo->query('SELECT COUNT(*) FROM lead_addresses WHERE lead_id='.(int)$initial['leadId'])->fetchColumn() === 1);
$privateId = call_api($cust,'leads',['targetProUserId'=>$pro->id]+$draft,201)['lead']['leadId'];
$pdo->exec("UPDATE leads SET expires_at=UTC_TIMESTAMP()-INTERVAL 1 MINUTE WHERE id=$privateId");
step('X08 unanswered targeted lead expires without widening', $search($other,$privateId) === []
    && $pdo->query("SELECT state FROM leads WHERE id=$privateId")->fetchColumn() === 'EXPIRED'
    && (int)$pdo->query("SELECT target_pro_user_id FROM leads WHERE id=$privateId")->fetchColumn() === $pro->id);
$outside = call_api($cust,'leads',['district'=>'Karatay']+$draft,201)['lead']['leadId'];
step('X08 outside district hidden', $search($pro,$outside) === []);
call_api($pro,'pro_offers',['leadId'=>$outside]+$bid,409);
call_api($cust,'leads',['district'=>'Karatay','targetProUserId'=>$pro->id]+$draft,409);
$late = call_api($cust,'leads',['slotStart'=>$startAt+8*3600,'slotEnd'=>$startAt+10*3600]+$draft,201)['lead']['leadId'];
step('X08 whole interval must fit working hours', $search($pro,$late) === []);
$prepare = static function(AppClient $who, int $offset) use ($draft,$startAt,$pro,$bid,$checkout): array {
    $new = ['slotStart'=>$startAt+$offset, 'slotEnd'=>$startAt+3600+$offset] + $draft;
    if ($offset > 0) {
        unset($new['budgetKurus']);
    }
    $l = call_api($who,'leads',$new,201)['lead'];
    step('X08 optional budget', $l['budgetKurus'] === ($new['budgetKurus'] ?? null));
    $o = call_api($pro,'pro_offers',['leadId'=>$l['leadId']]+$bid,201)['offer'];
    return ['offerVersion'=>1,'totalKurus'=>250000,'leadId'=>$l['leadId'],'offerId'=>$o['offerId'],'subMerchantId'=>$o['subMerchantId'],
        'idempotencyKey'=>bin2hex(random_bytes(12)),'consents'=>$checkout['consents']];
};
$a = $prepare($cust,0);
$b = $prepare($second,1800);
step('X08 other customer cannot see open lead', $search($second,$a['leadId']) === []);
$matched = $search($pro,$a['leadId'],'&minBudgetKurus=260000');
step('X08 pro sees public schedule without address', count($matched) === 1
    && $matched[0]['district'] === 'Selçuklu' && $matched[0]['slotEnd'] === $startAt+3600
    && !str_contains(json_encode($matched),'Daire') && !array_key_exists('privateAddress',$matched[0]));
step('X08 budget filter', $search($pro,$a['leadId'],'&minBudgetKurus=260001') === []
    && $search($pro,$b['leadId'],'&minBudgetKurus=10') === []);
$handles = [$cust->handle('POST','/api/checkout.php',$a), $second->handle('POST','/api/checkout.php',$b)];
$multi = curl_multi_init();
foreach ($handles as $handle) {
    curl_multi_add_handle($multi, $handle);
}
do {
    $status = curl_multi_exec($multi, $active);
    if ($active) {
        curl_multi_select($multi, 0.2);
    }
} while ($active && $status === CURLM_OK);
$codes = array_map(fn ($h) => curl_getinfo($h,CURLINFO_RESPONSE_CODE), $handles);
$winner = $codes[0] === 200 ? 0 : 1;
$won = json_decode((string)curl_multi_getcontent($handles[$winner]),true);
curl_multi_close($multi);
sort($codes);
step('X08 two concurrent checkouts return 200 and 409', $codes === [200,409]);
$win = (int)$won['jobId'];
$pdo->exec("UPDATE users SET role='ADMIN' WHERE id=$other->id");
step('X08 admin list excludes address', array_column(call_api($other,'escrow_jobs',null)['requests'],'private_address','id')[$win] === null);
call_api($other, 'escrow_jobs', ['action'=>'transition_escrow','request_id'=>$win,'next_status'=>'WORK_IN_PROGRESS'], 403);
$pdo->exec("UPDATE users SET role='MASTER' WHERE id=$other->id");
$pdo->exec("UPDATE escrow_transactions SET provider='PAYTR',webhook_verified=0 WHERE service_request_id=$win");
step('X08 unverified provider hides address', array_column(call_api($pro,'escrow_jobs',null)['requests'],'private_address','id')[$win] === null);
$pdo->exec("UPDATE escrow_transactions SET provider='FAKE' WHERE service_request_id=$win");
$pdo->exec("UPDATE service_requests SET visit_issue='CANCELLED' WHERE id=$win");
step('X08 refund request hides address', array_column(call_api($pro,'escrow_jobs',null)['requests'],'private_address','id')[$win] === null);
$pdo->exec("UPDATE service_requests SET visit_issue=NULL WHERE id=$win");
$busyAt = $startAt + $winner*1800;
$loser = $winner ? $a : $b;
step('X08 only one confirmed job and charge', (int)$pdo->query("SELECT COUNT(*) FROM service_requests r
    JOIN escrow_transactions et ON et.service_request_id=r.id WHERE r.master_id=$pro->id
    AND r.escrow_status='FUNDS_HELD_IN_POOL' AND et.status='HELD'")->fetchColumn() === 1);
step('X08 overlapping lead no longer matched', $search($pro,$loser['leadId']) === []);
$pdo->exec("UPDATE service_requests SET escrow_status='PENDING_PAYMENT' WHERE id=$win");
step('X08 pending payment also holds slot', $search($pro,$loser['leadId']) === []);
$pdo->exec("UPDATE service_requests SET escrow_status='FUNDS_HELD_IN_POOL' WHERE id=$win");
$adjacent = $prepare($cust, $busyAt-$startAt+3600);
$next = call_api($cust,'checkout',$adjacent)['jobId'];
$move = ['action'=>'visit','request_id'=>$next,'operation'=>'PROPOSE','timestamp'=>$busyAt+900,'revision'=>0];
call_api($cust,'escrow_jobs',$move);
call_api($pro,'escrow_jobs',['operation'=>'ACCEPT','revision'=>1]+$move,409);
$times = $pdo->query("SELECT UNIX_TIMESTAMP(visit_at),UNIX_TIMESTAMP(visit_end_at) FROM service_requests WHERE id=$next")->fetch(PDO::FETCH_NUM);
step('X08 adjacent allowed and conflicting move preserves original window',array_map('intval',$times) === [$busyAt+3600,$busyAt+7200]);
call_api($pro,'escrow_jobs',['operation'=>'DECLINE','revision'=>1]+$move);
call_api($cust,'escrow_jobs',['timestamp'=>$busyAt+10800,'revision'=>2]+$move);
call_api($pro,'escrow_jobs',['operation'=>'ACCEPT','revision'=>3]+$move);
step('X08 successful move retains duration',(int)$pdo->query("SELECT TIMESTAMPDIFF(SECOND,visit_at,visit_end_at)
    FROM service_requests WHERE id=$next")->fetchColumn() === 3600);
$pdo->exec("UPDATE service_requests SET escrow_status='REFUNDED' WHERE id=$win");
step('X08 refunded slot released', count($search($pro,$loser['leadId'])) === 1);
$jobs = call_api($pro,'escrow_jobs',null)['requests'];
step('X08 no address after refund', array_column($jobs,'private_address','id')[$win] === null);
