<?php
declare(strict_types=1);

require_once __DIR__ . '/job_clients.php';
require_once __DIR__ . '/../../includes/payments/paytr_callback.php';
if (getenv('USTANOMI_ENV') !== 'test' || getenv('USTANOMI_PAYMENT_PROVIDER') !== 'fake') {
    throw new RuntimeException('Use the isolated fixture');
}

init_secure_session(); // The audit writer needs a session before the first CLI progress line.
$key = bin2hex(random_bytes(16));
$salt = bin2hex(random_bytes(16));
$run = bin2hex(random_bytes(3));
$queries = 0;
$gateway = new PaytrGateway('fixture', $key, $salt, true,
    static function (string $url, array $fields) use (&$queries): ?string {
        if ($url !== PAYTR_STATUS_URL) {
            throw new LogicException('Only status is permitted');
        }
        $queries++;
        if (str_starts_with($fields['merchant_oid'], 'offline') && $queries === 3) {
            return null;
        }
        return json_encode(['status'=>'success','merchant_oid'=>$fields['merchant_oid'],'payment_amount'=>'500,00',
            'payment_total'=>'513.40','currency'=>'TL','test_mode'=>'1','taksit'=>'3'], JSON_THROW_ON_ERROR);
    });
$col = fn (string $sql) => $pdo->query($sql)->fetchColumn();
$cases = [
    'exact' => [50000,'HELD','SIGNED_CALLBACK',0],
    'short' => [49999,'AMOUNT_REVIEW','UNDERPAID',null],
    'excess' => [50001,'AMOUNT_REVIEW','UNEXPLAINED_EXCESS',null],
    'valid' => [51340,'HELD','PAYTR_STATUS_INSTALLMENT',1340],
    'offline' => [51340,'HELD','PAYTR_STATUS_INSTALLMENT',1340],
    'late' => [49999,'LATE_PAID','LATE_CALLBACK',null],
    'conflict' => [50000,'AMOUNT_REVIEW','JOB_PRICE_CONFLICT',null],
];
$ids = [];
foreach ($cases as $tag => [$paid,$status,$source,$fee]) {
    $oid = $tag . $run;
    $id = $ids[$tag] = job($pdo,$cust->id,$pro->id,$tag === 'late' ? 'PAYMENT_FAILED' : 'PENDING_PAYMENT',$run,$tag);
    $pdo->prepare("UPDATE escrow_transactions SET provider='PAYTR',provider_reference=?,status=?,webhook_verified=0
        WHERE service_request_id=?")->execute([$oid, $tag === 'late' ? 'EXPIRED' : 'PENDING', $id]);
    if ($tag === 'conflict') {
        $pdo->exec("UPDATE service_requests SET agreed_amount_cents=50100 WHERE id=$id");
    }
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,details,state,assigned_job_id)
        VALUES (?,?,'Test','Test','OFFER_ACCEPTED',?)")->execute([$cust->id,$phones[0],"E2E-$tag-$run"]);
    $leadId = (int)$pdo->lastInsertId();
    $pdo->prepare("INSERT INTO pro_offers (lead_id,pro_user_id,sub_merchant_id,pro_display_name,category,price_kurus,
        estimated_duration,warranty_label,proposal_note,state) VALUES (?,?,'Fixture','Pro','Test',50000,'1','Test','Test','ACCEPTED')")
        ->execute([$leadId,$pro->id]);
    $offerId = (int)$pdo->lastInsertId();
    $pdo->exec("UPDATE leads SET accepted_offer_id=$offerId WHERE id=$leadId");
    $post = ['merchant_oid'=>$oid,'total_amount'=>(string)$paid,'status'=>'success','taksit'=>'3',
        'payment_total'=>'513.40','payment_amount'=>'500.00','hash'=>paytr_callback_hash($oid,'success',(string)$paid,$salt,$key)];
    check("$tag verified form", $gateway->verifyWebhookSignature(http_build_query($post),[]));
    if ($tag === 'offline') {
        try {
            paytr_apply_callback($pdo,$post,$gateway);
            check('failed inquiry must throw',false);
        } catch (RuntimeException $e) {
            check('failed inquiry leaves payment pending', $e->getMessage()==='PAYTR_INSTALLMENT_QUERY_FAILED'
                && $col("SELECT status FROM escrow_transactions WHERE service_request_id=$id")==='PENDING');
        }
    }
    paytr_apply_callback($pdo,$post,$gateway);
    $before = $queries;
    check("$tag duplicate ignored", paytr_apply_callback($pdo,$post,$gateway) === 'DUPLICATE' && $queries === $before);
    $tx = $pdo->query("SELECT * FROM escrow_transactions WHERE service_request_id=$id")->fetch();
    check("$tag amount and source", $tx['status'] === $status && $tx['amount_source'] === $source
        && (int)$tx['amount_cents'] === 50000 && (int)$tx['collected_kurus'] === $paid
        && ($fee === null ? $tx['installment_fee_kurus'] === null : $tx['installment_fee_kurus'] !== null && (int)$tx['installment_fee_kurus'] === $fee));
    $ledger = $pdo->query("SELECT * FROM ledger_transactions WHERE lead_id=$leadId")->fetchAll();
    if ($status === 'HELD') {
        check("$tag one ledger split based on order", count($ledger) === 1 && (int)$ledger[0]['total_amount_kurus'] === 50000
            && (int)$ledger[0]['platform_commission_kurus'] === 6000 && (int)$ledger[0]['sub_merchant_share_kurus'] === 44000);
    } else {
        check("$tag no ledger", !$ledger);
    }
    [$c] = $pro->jobs(['action'=>'transition_escrow','request_id'=>$id,'next_status'=>'WORK_IN_PROGRESS']);
    check("$tag start permission", $status === 'HELD' ? $c === 200 : in_array($c,[403,409],true));
    if ($tag === 'late') {
        check('late charge exact refund basis', (int)$tx['late_paid_amount_cents'] === $paid);
    }
}
check('only excess triggers provider inquiry', $queries === 4);
check('one audit per disputed amount', (int)$col("SELECT COUNT(*) FROM security_audit_logs WHERE action='PAYTR_CALLBACK_AMOUNT_MISMATCH'") === 2);
check('review survives expiry worker', expire_stale_pending_payments($pdo,time()+86400) === []);
$pdo->exec("UPDATE escrow_transactions SET amount_checked_at='2026-12-15 20:59:59'");
$pdo->exec("UPDATE escrow_transactions SET amount_checked_at='2026-12-15 21:00:00' WHERE service_request_id={$ids['late']}");
$rows = array_column(paytr_daily_amounts($pdo,'2026-12-15'),null,'job_id');
check('Istanbul day boundary', count($rows) === 6 && count(paytr_daily_amounts($pdo,'2026-12-16')) === 1);
try {
    paytr_daily_amounts($pdo,'2026-02-30');
    check('reject invalid calendar day',false);
} catch (InvalidArgumentException) {
    check('reject invalid calendar day',true);
}
check('no payable rows for reviewed payments', !(int)$col("SELECT COUNT(*) FROM escrow_transactions
    WHERE status='AMOUNT_REVIEW' AND (payout_batch_id IS NOT NULL OR installment_fee_kurus IS NOT NULL)"));
check('day report preserves split and reason', (int)$rows[$ids['valid']]['installment_fee_kurus'] === 1340
    && (int)$rows[$ids['valid']]['installment_count'] === 3 && (int)$rows[$ids['valid']]['sub_merchant_share_kurus'] === 44000
    && $rows[$ids['excess']]['amount_source'] === 'UNEXPLAINED_EXCESS');
require __DIR__ . '/money_recovery.php';
exit($fail ? 1 : 0);
