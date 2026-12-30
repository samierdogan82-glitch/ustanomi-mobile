<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli' || getenv('USTANOMI_ENV') !== 'test' || !getenv('E2E_TMP')
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    exit(1);
}

require __DIR__ . '/money_admins.php';
$dir = getenv('E2E_TMP');
$mode = static fn (string $name) => file_put_contents("$dir/mock-paytr", $name);
$ask = static fn (int $id, string $type) => (int)$api('A', ['action'=>'request','type'=>$type,
    'service_request_id'=>$id], 201, true, 'escrow')['approval_id'];
$approve = static fn (int $ap, string $decision, int $code = 200, string $who = 'B') =>
    $api($who,['action'=>'approve','approval_id'=>$ap,'decision'=>$decision],$code,true,'escrow');
$refunds = static fn () => is_file("$dir/refunds") ? file("$dir/refunds") : [];
$mode('normal');
$accept = $ask($ids['short'],'AMOUNT_ACCEPT');
$approve($accept,'execute',403,'A');
$approve($accept,'execute');
$approve($accept,'execute',409);
check('accept actual collection, exact single ledger split', (int)$col("SELECT COUNT(*) FROM ledger_transactions
    WHERE total_amount_kurus=49999 AND sub_merchant_share_kurus+platform_commission_kurus=49999")===1
    && (int)$col("SELECT agreed_amount_cents FROM service_requests WHERE id={$ids['short']}")===49999);

$ap = $ask($ids['excess'],'AMOUNT_REFUND');
$approve($ap,'execute',403,'A');
$pdo->query("SELECT GET_LOCK('ustanomi:refund:$ap',0)")->fetchColumn();
try {
    check('concurrent executor excluded before HTTP',
        $approve($ap,'execute',409)['error']==='APPROVAL_BUSY' && !$refunds());
} finally {
    $pdo->query("SELECT RELEASE_LOCK('ustanomi:refund:$ap')")->fetchColumn();
}
$mode('lost');
check('lost response is uncertain', $approve($ap,'execute',502)['error']==='REFUND_UNCERTAIN');
check('no reference, executing, cannot reject', $col("SELECT status FROM admin_dual_approvals WHERE id=$ap
    AND refund_reference IS NULL AND refund_request_ref='USTREF$ap'")==='EXECUTING');
$approve($ap,'reject',409);
$approve($ap,'recover',403,'A');
$mode('offline');
$approve($ap,'recover',502);
check('unknown status never resends',count($refunds())===1);
$mode('normal');
$approve($ap,'recover');
$approve($ap,'recover',409);
check('one full refund of actual collection, audited recovery',count($refunds())===1
    && json_decode($refunds()[0],true)['return_amount']==='500.01'
    && $col("SELECT refund_reference FROM escrow_transactions WHERE status='REFUNDED_TO_CUSTOMER'
        AND service_request_id={$ids['excess']}")==="USTREF$ap"
    && (int)$col("SELECT COUNT(*) FROM admin_audit_log WHERE action='REFUND_RECOVERY'")===2);

$crash = $ask($ids['conflict'],'AMOUNT_REFUND');
$pdo->exec("UPDATE admin_dual_approvals SET status='EXECUTING' WHERE id=$crash");
$mode('change-job');
$approve($crash,'recover',409);
check('empty status permits one send, reference durable despite final state change',
    count($refunds())===2 && $col("SELECT refund_reference FROM admin_dual_approvals
        WHERE id=$crash AND status='EXECUTING'")==="USTREF$crash");
$pdo->exec("UPDATE service_requests SET escrow_status='PENDING_PAYMENT' WHERE id={$ids['conflict']}");
$mode('normal');
$approve($crash,'recover');
check('finish with saved reference never resends', count($refunds())===2);

// Partial refund is the risky case: the provider could accept the same amount twice.
$id = $ids['exact'];
$pdo->exec("UPDATE service_requests SET escrow_status='DISPUTED' WHERE id=$id");
$pdo->prepare("INSERT INTO admin_dual_approvals (action_type,service_request_id,amount_kurus,pro_net_kurus,
    platform_fee_kurus,customer_refund_kurus,requested_by_admin_id,reason,idempotency_key,dispute_final_decision,suggested_decision)
    VALUES ('DISPUTE_DECISION',?,50000,35200,4800,10000,?,'Synthetic partial refund',?,'PARTIAL_SETTLEMENT','PARTIAL_SETTLEMENT')")
    ->execute([$id,$admins['A']['id'],"partial-$run"]);
$partial = (int)$pdo->lastInsertId();
$mode('lost');
$pdo->exec("UPDATE escrow_transactions SET collected_kurus=9999 WHERE service_request_id=$id");
check('refund cannot exceed actual collection', $approve($partial,'execute',409)['error']==='ESCROW_AMOUNT_OR_STATE_CHANGED'
    && count($refunds())===2);
$pdo->exec("UPDATE escrow_transactions SET collected_kurus=50000 WHERE service_request_id=$id");
$approve($partial,'execute',502);
$mode('normal');
$approve($partial,'recover');
check('partial refund response lost, only one refund and one decision',
    count($refunds())===3 && json_decode($refunds()[2],true)['reference_no']==="USTREF$partial"
    && (int)$col("SELECT COUNT(*) FROM escrow_dispute_decisions WHERE service_request_id=$id AND customer_refund_kurus=10000")===1);
check('three different approval references',count(array_unique(array_map(
    static fn ($r)=>json_decode($r,true)['reference_no'],$refunds())))===3);
unlink("$dir/mock-paytr");
