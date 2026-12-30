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
require __DIR__ . '/money_admins.php';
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
// FP-O7: four-eyes settlement request -> self-approve refused -> support refused -> B approves -> void -> re-record
$srKey = 'settle-req-' . $run;
$reqA = $api('A',$input,200,true,'finance',$srKey);
$revId = (int)$reqA['review_id'];
check('FP-O7 record_settlement creates PENDING review', $reqA['status']==='PENDING' && $revId>0);
check('FP-O7 same key replay returns same review', $api('A',$input,200,true,'finance',$srKey)['idempotent_replay']===true);
$api('A',['vat_kurus'=>0]+$input,409,true,'finance',$srKey); // FP-D6 conflict
$api('A',['action'=>'approve_review','review_id'=>$revId],403);
$api('C',['action'=>'approve_review','review_id'=>$revId],403);
$api('B',['action'=>'approve_review','review_id'=>$revId]);
$settled = $view($id)['settlement'];
check('FP-O7 partial gross conserved after four-eyes approve', (int)$settled['withheld_kurus']===300 && (int)$settled['bank_net_kurus']===30880
    && (int)$settled['approved_by']===$admins['B']['id']
    && array_sum(array_intersect_key($settled,array_flip(['refund_kurus','platform_fee_kurus','provider_fee_kurus','withheld_kurus','bank_net_kurus'])))===50000);
// Void settlement via four-eyes and re-record cleanly
$voidReq = $api('A',['action'=>'void_settlement','job_id'=>$id]);
$voidRev = (int)$voidReq['review_id'];
$api('A',['action'=>'approve_review','review_id'=>$voidRev],403);
$api('B',['action'=>'approve_review','review_id'=>$voidRev]);
check('FP-O7 voided settlement kept in DB and clears active slot',
    (int)$col("SELECT COUNT(*) FROM payout_settlements WHERE tx_id=$tx AND voided_at IS NOT NULL")===1
    && $view($id)['settlement']===null);
$reSet = $api('A',$input);
$api('B',['action'=>'approve_review','review_id'=>(int)$reSet['review_id']]);
$settled = $view($id)['settlement'];
check('FP-O7 re-recorded settlement active alongside voided history',
    $settled!==null && (int)$col("SELECT COUNT(*) FROM payout_settlements WHERE tx_id=$tx")===2);

$exempt = job($pdo,$cust->id,$pro->id,'CUSTOMER_APPROVED_RELEASED',$run,'exempt');
$pdo->exec("UPDATE escrow_transactions SET status='RELEASED_TO_MASTER' WHERE service_request_id=$exempt");
$exReq = $api('A',['job_id'=>$exempt,'vat_kurus'=>8333,'tax_status'=>'EXEMPT','exemption_reason'=>'Documented test exception']+$input);
$api('B',['action'=>'approve_review','review_id'=>(int)$exReq['review_id']]);
$ex = $view($exempt)['settlement'];
check('exception visible with no withholding', $ex['exemption_reason']==='Documented test exception'
    && (int)$ex['withheld_kurus']===0 && (int)$ex['bank_net_kurus']===43500);
check('T28 separate VAT and tax base', (int)$ex['vat_kurus']===8333 && (int)$ex['base_kurus']===41667);
$success = job($pdo,$cust->id,$pro->id,'CUSTOMER_APPROVED_RELEASED',$run,'normal');
$pdo->exec("UPDATE service_requests SET agreed_amount_cents=250000 WHERE id=$success");
$pdo->exec("UPDATE escrow_transactions SET status='RELEASED_TO_MASTER',amount_cents=250000, collected_kurus=263400,
    installment_fee_kurus=13400 WHERE service_request_id=$success");
$norReq = $api('A',['job_id'=>$success,'vat_kurus'=>41667,'provider_fee_kurus'=>2500]+$input);
$api('B',['action'=>'approve_review','review_id'=>(int)$norReq['review_id']]);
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
$early = ['job_id'=>$success,'case_ref'=>'SYNTH-EARLY']+$claim;
$pool = job($pdo,$cust->id,$pro->id,'FUNDS_HELD_IN_POOL',$run,'pool');
$poolClaim = ['job_id'=>$pool,'case_ref'=>'SYNTH-POOL']+$claim;
$api('A',['claimed_kurus'=>50001]+$poolClaim,409);
$api('A',$poolClaim);
check('chargeback before release and settlement',$view($pool)['chargeback']['status']==='OPEN');
$api('A',['action'=>'close_chargeback','debited_kurus'=>0,'result_ref'=>'REJECTED-POOL']+$poolClaim);
$api('A',$early);
check('pre-batch chargeback excluded from payable',!in_array($success,array_column($api('A',['action'=>'payouts'])['payable'],'job_id')));
$api('A',['action'=>'payout_create','tx_ids'=>[$normal['tx_id']]],409);
check('open chargeback blocks bank eligibility',!bank_matches_settlements($pdo,[$items[$normal['tx_id']]]));
$api('A',['action'=>'close_chargeback','debited_kurus'=>0,'result_ref'=>'REJECTED-EARLY']+$early);
check('rejected claim unblocks payment',bank_matches_settlements($pdo,[$items[$normal['tx_id']]]));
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
check('one closed case, no new refund or transfer',(int)$col('SELECT COUNT(*) FROM payment_chargebacks')===3
    && $col("SELECT status FROM payment_chargebacks WHERE tx_id=$tx")==='DEBITED'
    && (int)$col("SELECT COUNT(*) FROM payout_batches WHERE status='PAID' AND bank_net_kurus=30880")===1
    && (int)$col("SELECT payout_batch_id FROM escrow_transactions WHERE id=$tx")===$batch
    && (int)$col("SELECT COUNT(*) FROM admin_dual_approvals")===2 && count(FakeGateway::refunds())===2);

// FP-O5: four-eyes activate_profile
$pdo->prepare("INSERT INTO users (email,phone,phone_otp_verified,password_hash,full_name,role,is_active,is_suspended)
    VALUES ('fp-o5-pro@example.invalid','',0,'!','FP O5 Pro','MASTER',1,0)")->execute();
$o5Pro = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO pro_payout_profiles (user_id,legal_name,tax_id_hash,tax_id_hash_v,iban_encrypted,iban_masked,iban_last4,status)
    VALUES (?,'FP O5 Ltd',?,2,'enc','TR**1326','1326','READY')")->execute([$o5Pro, str_repeat('a', 64)]);
$actReq = $api('A', [
    'action' => 'activate_profile', 'user_id' => $o5Pro,
    'provider_acceptance_ref' => 'PAYTR-ACC-001',
    'provider_accepted_at' => gmdate('Y-m-d H:i:s', time() - 3600),
    'sub_merchant_key' => 'SMKEY_FPO5_1',
]);
$actRev = (int)$actReq['review_id'];
$api('A', ['action' => 'approve_review', 'review_id' => $actRev], 403);
$api('B', ['action' => 'approve_review', 'review_id' => $actRev]);
$o5Row = $pdo->query("SELECT status,provider,transfer_method,provider_acceptance_ref FROM pro_payout_profiles WHERE user_id=$o5Pro")->fetch(PDO::FETCH_ASSOC);
check('FP-O5 four-eyes activates payout profile',
    $o5Row['status']==='ACTIVE' && $o5Row['provider']==='PAYTR' && $o5Row['transfer_method']==='BANK_FILE'
    && $o5Row['provider_acceptance_ref']==='PAYTR-ACC-001');

// FP-O8: four-eyes fee change in settings.php (two SUPER_ADMINs from money_admins.php; single admin set blocked)
$api('S1', ['action' => 'set', 'key' => 'escrow_platform_fee_bps', 'value' => 1500], 409, true, 'settings');
$feeReq = $api('S1', ['action' => 'fee_change', 'value' => 1500, 'effective_from' => gmdate('Y-m-d H:i:s', time() + 60)], 200, true, 'settings');
$feeRev = (int)$feeReq['review_id'];
$api('S1', ['action' => 'approve_review', 'review_id' => $feeRev], 403, true, 'settings');
$api('S2', ['action' => 'approve_review', 'review_id' => $feeRev], 200, true, 'settings');
check('FP-O8 four-eyes fee_change creates setting version',
    (int)$col("SELECT COUNT(*) FROM platform_settings WHERE setting_key='escrow_platform_fee_bps'") >= 1);

// FP-O10: mark_late_refunded refuses unverified provider ref
$lateJob = job($pdo, $cust->id, $pro->id, 'PAYMENT_FAILED', $run, 'late');
$pdo->exec("UPDATE escrow_transactions SET status='LATE_PAID', late_paid_amount_cents=50000, late_paid_at=UTC_TIMESTAMP() WHERE service_request_id=$lateJob");
$lateTxId = (int)$col("SELECT id FROM escrow_transactions WHERE service_request_id=$lateJob");
$api('A', ['action' => 'mark_late_refunded', 'transaction_id' => $lateTxId, 'refund_reference' => 'UNVERIFIED-REF-999'], 409, true, 'escrow');
check('FP-O10 unverified late refund stays LATE_PAID',
    $col("SELECT status FROM escrow_transactions WHERE id=$lateTxId") === 'LATE_PAID');

// FP-D3: uq_dual_one_open blocks duplicate open approval at DB level
$d3Job = job($pdo, $cust->id, $pro->id, 'WORK_IN_PROGRESS', $run, 'd3');
$pdo->prepare("INSERT INTO admin_dual_approvals (action_type,service_request_id,amount_kurus,pro_net_kurus,platform_fee_kurus,customer_refund_kurus,requested_by_admin_id,reason,idempotency_key,status)
    VALUES ('ESCROW_RELEASE',?,50000,44000,6000,0,?,'First','d3-1-$run','PENDING')")->execute([$d3Job, $admins['A']['id']]);
$d3Blocked = false;
try {
    $pdo->prepare("INSERT INTO admin_dual_approvals (action_type,service_request_id,amount_kurus,pro_net_kurus,platform_fee_kurus,customer_refund_kurus,requested_by_admin_id,reason,idempotency_key,status)
        VALUES ('ESCROW_REFUND',?,50000,0,0,50000,?,'Second','d3-2-$run','PENDING')")->execute([$d3Job, $admins['B']['id']]);
} catch (PDOException $e) {
    $d3Blocked = $e->getCode() === '23000';
}
check('FP-D3 uq_dual_one_open rejects second open approval', $d3Blocked);

// FP-D9: pending admin ESCROW_RELEASE does not block customer DISPUTED transition
[$d9Code] = $cust->jobs(['action' => 'transition_escrow', 'request_id' => $d3Job, 'next_status' => 'DISPUTED',
    'reason_code' => 'INCOMPLETE', 'description' => 'Bekleyen serbest bırakma varken itiraz açıldı.']);
check('FP-D9 customer dispute supersedes pending release',
    $d9Code === 200
    && $col("SELECT escrow_status FROM service_requests WHERE id=$d3Job") === 'DISPUTED'
    && $col("SELECT status FROM admin_dual_approvals WHERE service_request_id=$d3Job") === 'REJECTED');

// FP-D10: four-eyes cancel_batch frees transactions
$normTx = (int)$normal['tx_id'];
$pdo->prepare("INSERT INTO payout_batches (batch_code,idempotency_key,status,items_count,gross_kurus,pro_net_kurus,bank_net_kurus,platform_fee_kurus,items_json,created_by_admin_id)
    VALUES ('CANCEL-TEST','cancel-idem-$run','PENDING_APPROVAL',1,250000,220000,215417,30000,?,?)")
    ->execute([json_encode([$items[$normTx]]), $admins['A']['id']]);
$cbId = (int)$pdo->lastInsertId();
$pdo->exec("UPDATE escrow_transactions SET payout_batch_id=$cbId WHERE id=$normTx");
$canReq = $api('A', ['action' => 'cancel_batch', 'batch_id' => $cbId]);
$canRev = (int)$canReq['review_id'];
$api('A', ['action' => 'approve_review', 'review_id' => $canRev], 403);
$api('B', ['action' => 'approve_review', 'review_id' => $canRev]);
check('FP-D10 four-eyes cancel_batch cancels batch and releases tx',
    $col("SELECT status FROM payout_batches WHERE id=$cbId") === 'CANCELLED'
    && $col("SELECT payout_batch_id FROM escrow_transactions WHERE id=$normTx") === null);

// FP-O9 & FP-O6 checks
$rep = $api('A', ['action' => 'commission']);
check('FP-O9 commission report returns rows', is_array($rep['rows'] ?? null));
$pList = $api('A', ['action' => 'payouts']);
$bFirst = $pList['batches'][0] ?? [];
check('FP-O6 payouts list exposes download tracking columns',
    array_key_exists('download_count', $bFirst) && array_key_exists('first_download_by', $bFirst));

exit($fail ? 1 : 0);
