<?php
declare(strict_types=1);

require_once __DIR__ . '/job_clients.php';
require_once __DIR__ . '/../../includes/admin-money.php';
require_once __DIR__ . '/../../includes/bank-eligibility.php';
if (getenv('USTANOMI_ENV') !== 'test' || getenv('USTANOMI_PAYMENT_PROVIDER') !== 'fake'
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D',(string)getenv('DB_NAME'))) {
    throw new RuntimeException('Requires the disposable test database');
}
init_secure_session();
$run = bin2hex(random_bytes(3));
$col = fn (string $sql) => $pdo->query($sql)->fetchColumn();
$admins = [];
foreach (['A'=>'FINANCE','B'=>'FINANCE','C'=>'SUPPORT'] as $name=>$role) {
    $pdo->prepare("INSERT INTO admin_users (email,password_hash,full_name,role,is_active,created_at)
        VALUES (?,'disabled',?,?,1,NOW()-INTERVAL 3 DAY)")->execute(["$name@example.invalid",$name,$role]);
    $id = (int)$pdo->lastInsertId();
    $token = bin2hex(random_bytes(32));
    $csrf = bin2hex(random_bytes(32));
    $pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at)
        VALUES (?,?,?,1,'127.0.0.1','fixture',NOW(),NOW(),NOW()+INTERVAL 12 HOUR)")->execute([$id,hash('sha256',$token),$csrf]);
    $admins[$name] = compact('id','role','token','csrf')+['linked_user_id'=>null];
}
$api = static function (string $who, array $payload, int $expected=200, bool $valid=true) use ($admins,$base): array {
    $admin = $admins[$who];
    $get = in_array($payload['action'],['finance_job','payouts'],true);
    $ch = curl_init($base . '/api/admin/finance.php' . ($get ? '?' . http_build_query($payload) : ''));
    $headers = ['Content-Type: application/json','Idempotency-Key: ' . bin2hex(random_bytes(16))];
    if ($valid) {
        $headers[] = 'X-Admin-CSRF: '.$admin['csrf'];
    }
    curl_setopt_array($ch,[CURLOPT_RETURNTRANSFER=>true,CURLOPT_HTTPHEADER=>$headers,
        CURLOPT_COOKIE=>'ust_admin='.$admin['token'], CURLOPT_TIMEOUT=>10]);
    if (!$get) {
        curl_setopt($ch,CURLOPT_POSTFIELDS,json_encode($payload+['reason'=>'Synthetic reconciliation test'],JSON_THROW_ON_ERROR));
    }
    $body = curl_exec($ch);
    $code = curl_getinfo($ch,CURLINFO_RESPONSE_CODE);
    $data = json_decode((string)$body,true);
    check($payload['action']." $who HTTP $expected",$code === $expected && is_array($data),$code . ' ' . ($data['error'] ?? 'no code'));
    if (!is_array($data) || $code !== $expected) {
        exit(1);
    }
    return $data;
};
$view = fn (int $id) => $api('A',['action'=>'finance_job','job_id'=>$id])['job'];
$payment = static function (int $refund, string $tag) use ($pdo,$cust,$pro,$admins,$run): int {
    $id = job($pdo,$cust->id,$pro->id,'WORK_IN_PROGRESS',$run,$tag);
    [$code] = $cust->jobs(['action'=>'transition_escrow','request_id'=>$id,'next_status'=>'DISPUTED',
        'reason_code'=>'INCOMPLETE','description'=>'Test için teslimin eksik kalan kısmı bildirildi.']);
    check("$tag customer opens dispute", $code === 200);
    $net = 50000-$refund;
    $fee = intdiv($net*12,100);
    $decision = $net ? 'PARTIAL_SETTLEMENT' : 'FULL_REFUND_TO_CUSTOMER';
    $pdo->prepare("INSERT INTO admin_dual_approvals (action_type,service_request_id,amount_kurus,pro_net_kurus,
        platform_fee_kurus,customer_refund_kurus,requested_by_admin_id,reason,idempotency_key,status,dispute_final_decision,suggested_decision)
        VALUES ('DISPUTE_DECISION',?,50000,?,?,?,?,'Fixture decision',?,'PENDING',?,?)")
        ->execute([$id,$net-$fee,$fee,$refund,$admins['A']['id'],"test-$run-$tag",$decision,$decision]);
    $approval = (int)$pdo->lastInsertId();
    $count = count(FakeGateway::refunds());
    admin_execute_approval($pdo,$admins['B'],$approval,"test-$run-$tag",'Fixture decision');
    try {
        admin_execute_approval($pdo,$admins['B'],$approval,"test-$run-$tag",'Fixture retry');
        check("$tag repeat refused",false);
    } catch (AdminMoneyError $ex) {
        check("$tag repeat refused",$ex->errorCode==='APPROVAL_NOT_PENDING');
    }
    check("$tag one provider refund",count(FakeGateway::refunds())===$count+1 && FakeGateway::refunds()[$count]['kurus']===$refund);
    return $id;
};
$full = $payment(50000,'full');
$result = $view($full);
check('full refund leaves no pro share or commission',$result['gross_kurus']===0 && $result['pro_net_kurus']===0
    && $result['platform_fee_kurus']===0 && $result['refund_kurus']===50000);
$id = $payment(14000,'partial');
$job = $view($id);
$tx = (int)$job['tx_id'];
check('partial settlement uses corrected fee and prior refund',$job['platform_fee_kurus']===4320
    && $job['refund_kurus']===14000 && $job['pro_net_kurus']===31680 && $job['refund_reference']);
$input = ['action'=>'record_settlement','job_id'=>$id,'tax_status'=>'WITHHOLD','vat_kurus'=>6000,
    'provider_fee_kurus'=>500,'tax_evidence'=>'TEST-CPA','service_invoice'=>'TEST-SERVICE',
    'accountant_ref'=>'TEST-REVIEW','commission_invoice'=>'TEST-COMMISSION','provider_statement'=>'TEST-PROVIDER'];
$api('C',$input,403);
$api('A',$input,403,false);
$api('A',['action'=>'payout_create','tx_ids'=>[$tx]],409);
$api('A',['tax_status'=>'EXEMPT']+$input,409);
$api('A',['tax_status'=>'PENDING']+$input,409);
$api('A',['accountant_ref'=>'']+$input,409);
$preview = $api('A',['action'=>'preview_settlement']+$input)['preview'];
check('preview does not finalize money', $preview['bank_net_kurus']===30880 && (int)$col('SELECT COUNT(*) FROM payout_settlements')===0);
$api('A',$input);
check('same settlement replay', $api('A',$input)['idempotent_replay']);
$api('A',['vat_kurus'=>0]+$input,409);
$settled = $view($id)['settlement'];
check('partial gross conserved', (int)$settled['withheld_kurus']===300 && (int)$settled['bank_net_kurus']===30880
    && array_sum(array_intersect_key($settled,array_flip(['refund_kurus','platform_fee_kurus','provider_fee_kurus','withheld_kurus','bank_net_kurus'])))===50000);
$exempt = job($pdo,$cust->id,$pro->id,'CUSTOMER_APPROVED_RELEASED',$run,'exempt');
$pdo->exec("UPDATE escrow_transactions SET status='RELEASED_TO_MASTER' WHERE service_request_id=$exempt");
$api('A',['job_id'=>$exempt,'vat_kurus'=>8333,'tax_status'=>'EXEMPT','exemption_reason'=>'Documented test exception']+$input);
$ex = $view($exempt)['settlement'];
check('exception visible with no withholding', $ex['exemption_reason']==='Documented test exception'
    && (int)$ex['withheld_kurus']===0 && (int)$ex['bank_net_kurus']===43500);
check('T28 separate VAT and tax base', (int)$ex['vat_kurus']===8333 && (int)$ex['base_kurus']===41667);
$success = job($pdo,$cust->id,$pro->id,'CUSTOMER_APPROVED_RELEASED',$run,'normal');
$pdo->exec("UPDATE service_requests SET agreed_amount_cents=250000 WHERE id=$success");
$pdo->exec("UPDATE escrow_transactions SET status='RELEASED_TO_MASTER',amount_cents=250000, collected_kurus=263400,
    installment_fee_kurus=13400 WHERE service_request_id=$success");
$api('A',['job_id'=>$success,'vat_kurus'=>41667,'provider_fee_kurus'=>2500]+$input);
$normal = $view($success);
check('T13 fees and tax exclude installment difference', (int)$normal['settlement']['bank_net_kurus']===215417
    && (int)$normal['settlement']['base_kurus']===208333 && (int)$normal['settlement']['platform_fee_kurus']===30000
    && (int)$normal['installment_fee_kurus']===13400);
$items = array_column($api('A',['action'=>'payouts'])['payable'],null,'tx_id');
$item = $items[$tx];
check('bank rows recheck evidence',bank_matches_settlements($pdo,[$item])
    && !bank_matches_settlements($pdo,[['bank_net_kurus'=>31680]+$item]));
$api('A',['action'=>'payout_create','tx_ids'=>[$tx]],409);
$claim = ['job_id'=>$id,'action'=>'open_chargeback','case_ref'=>'SYNTH-1','claimed_kurus'=>50000];
$api('A',$claim,409);
// An approved fixture batch substitutes for the provider-only export. No bank file is produced.
$pdo->prepare("INSERT INTO payout_batches (batch_code,idempotency_key,status,items_count,gross_kurus,
    pro_net_kurus,bank_net_kurus,platform_fee_kurus,items_json,created_by_admin_id,approved_by_admin_id)
    VALUES ('SYNTH-BATCH','synthetic-idempotency','APPROVED',1,36000,31680,30880,4320,?,?,?)")
    ->execute([json_encode([$item]),$admins['A']['id'],$admins['B']['id']]);
$batch = (int)$pdo->lastInsertId();
$pdo->exec("UPDATE escrow_transactions SET payout_batch_id=$batch WHERE id=$tx");
$bank = ['action'=>'payout_mark_paid','batch_id'=>$batch,'bank_reference'=>'SYNTH-BANK','bank_paid_kurus'=>30880];
$api('B',['bank_paid_kurus'=>30881]+$bank,422);
check('one kurus mismatch cannot mark paid',$col("SELECT status FROM payout_batches WHERE id=$batch")==='APPROVED');
$api('B',$bank);
$api('B',$bank,409);
$api('A',$claim);
check('same case different operator retains owner',$api('B',$claim)['idempotent_replay']);
$api('B',['case_ref'=>'SYNTH-2']+$claim,409);
$queue = $api('A',['action'=>'payouts'])['open_chargebacks'];
check('one open case visible in queue',count($queue)===1 && (int)$queue[0]['job_id']===$id);
$case = $view($id)['chargeback'];
check('case matches bank and refund',(int)$case['owner_id']===$admins['A']['id'] && $case['bank_reference']==='SYNTH-BANK'
    && (int)$case['prior_refund_kurus']===14000 && $case['prior_refund_ref']===$job['refund_reference']);
$close = ['action'=>'close_chargeback','job_id'=>$id,'case_ref'=>'SYNTH-1','result_ref'=>'RESULT-1','debited_kurus'=>36000];
$api('B',$close,409);
$api('A',['debited_kurus'=>36001]+$close,409);
$api('A',$close);
check('close replay ignored',$api('A',$close)['idempotent_replay']);
check('repeat after closure cannot reopen',$api('B',$claim)['idempotent_replay']);
check('closed case removed from queue',$api('A',['action'=>'payouts'])['open_chargebacks']===[]);
check('one closed case, no new refund or transfer',(int)$col('SELECT COUNT(*) FROM payment_chargebacks')===1
    && $col("SELECT status FROM payment_chargebacks WHERE tx_id=$tx")==='DEBITED'
    && (int)$col("SELECT COUNT(*) FROM payout_batches WHERE status='PAID' AND bank_net_kurus=30880")===1
    && (int)$col("SELECT payout_batch_id FROM escrow_transactions WHERE id=$tx")===$batch
    && (int)$col("SELECT COUNT(*) FROM admin_dual_approvals")===2 && count(FakeGateway::refunds())===2);
exit($fail ? 1 : 0);
