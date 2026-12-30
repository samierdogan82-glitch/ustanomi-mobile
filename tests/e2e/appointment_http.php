<?php
declare(strict_types=1);

require_once __DIR__ . '/job_clients.php';
require_once __DIR__ . '/../../includes/admin-money.php';

$second = (string)getenv('E2E_SECOND');
if (!preg_match('#^http://127\.0\.0\.1:\d+$#D', $second) || $second === $base
    || getenv('USTANOMI_PAYMENT_PROVIDER') !== 'fake') {
    throw new RuntimeException('Requires two isolated loopback servers and fake gateway');
}
$worker = new AppClient($second);
$worker->login($phones[1], $otp);
$run = bin2hex(random_bytes(3));
$new = fn (string $tag) => job($pdo, $cust->id, $pro->id, 'FUNDS_HELD_IN_POOL', $run, $tag);
$col = fn (string $sql) => $pdo->query($sql)->fetchColumn();
$visit = fn (int $id, string $op, int $rev = 0, ?int $time = null) => ['action' => 'visit', 'request_id' => $id,
    'operation' => $op, 'revision' => $rev, 'timestamp' => $time];
$start = fn (int $id) => ['action' => 'transition_escrow', 'request_id' => $id, 'next_status' => 'WORK_IN_PROGRESS'];
$pdo->exec("INSERT INTO admin_users (email,password_hash,full_name,role,is_active)
    VALUES ('a@example.invalid','disabled','A','FINANCE',0),('b@example.invalid','disabled','B','FINANCE',0)");
$a = (int)$col("SELECT id FROM admin_users WHERE email = 'a@example.invalid'");
$b = ['id' => (int)$col("SELECT id FROM admin_users WHERE email = 'b@example.invalid'"), 'role' => 'FINANCE', 'linked_user_id' => null];
$queue = function (int $id) use ($pdo, $a, $run): int {
    $pdo->prepare("INSERT INTO admin_dual_approvals (action_type, service_request_id, amount_kurus, pro_net_kurus,
        platform_fee_kurus, customer_refund_kurus, requested_by_admin_id, reason, idempotency_key, status)
        VALUES ('ESCROW_REFUND', ?, 50000, 0, 0, 50000, ?, 'E2E tam iade', ?, 'PENDING')")
        ->execute([$id, $a, "refund-$id-$run"]);
    return (int)$pdo->lastInsertId();
};
foreach (['CANCELLED', 'PRO_ABSENT'] as $op) {
    $id = $new($op);
    $cancel = $visit($id, $op);
    check("$op only the customer", $other->jobs($cancel)[0] === 403 && $pro->jobs($cancel)[0] === 403);
    [$code,$json] = $cust->jobs($cancel);
    check("$op customer request", $code === 200, json_encode([$code,$json]));
    check("$op no repeat, start or parallel dispute", $cust->jobs($cancel)[0] === 409 && $pro->jobs($start($id))[0] === 409
        && $cust->jobs(['action' => 'transition_escrow', 'request_id' => $id, 'next_status' => 'DISPUTED',
            'reason_code' => 'NOT_STARTED', 'description' => 'Usta bugün işe başlamadı, bekledim.'])[0] === 409);
    check("$op funds held", $col("SELECT status FROM escrow_transactions WHERE service_request_id=$id") === 'HELD');
    $ap = $queue($id);
    $before = count(FakeGateway::refunds());
    foreach ([$a, $b['id'], $b['id']] as $index => $admin) {
        try {
            $result = admin_execute_approval($pdo, ['id' => $admin] + $b, $ap, "test-$run-$index-$id", 'E2E tam iade');
        } catch (AdminMoneyError $e) {
            $result = $e->errorCode;
        }
        check("$op approval $index", $result === ['FOUR_EYES_REQUIRED','REFUNDED','APPROVAL_NOT_PENDING'][$index], $result);
    }
    check("$op exactly one full refund", array_slice(FakeGateway::refunds(), $before) === [
        ['providerReference' => "FAKE-PAY-$op-$run", 'kurus' => 50000]]
        && $col("SELECT status FROM escrow_transactions WHERE service_request_id=$id AND refund_reference IS NOT NULL") === 'REFUNDED_TO_CUSTOMER');
    check("$op two notices per party", (int)$col("SELECT COUNT(*) FROM (SELECT user_id FROM user_notifications
        WHERE body LIKE '#$id · %' AND user_id IN ($cust->id,$pro->id) GROUP BY user_id HAVING COUNT(*)=2 AND SUM(title='İade tamamlandı')=1) n") === 2);
}
$id = $new('expired');
$pdo->exec("UPDATE service_requests SET visit_early_until=UTC_TIMESTAMP() - INTERVAL 1 SECOND WHERE id=$id");
check('after pilot window no synthetic consent', $pro->jobs($start($id))[0] === 200
    && $col("SELECT visit_consent FROM service_requests WHERE id=$id") === null);
$id = $new('pending');
$queue($id);
check('pending approval locks start and cancellation', $pro->jobs($start($id))[0] === 409 && $cust->jobs($visit($id,'CANCELLED'))[0] === 409);
$id = $new('absent');
$absent = $visit($id, 'CUSTOMER_ABSENT');
check('customer absent only assigned pro', $cust->jobs($absent)[0] === 403 && $other->jobs($absent)[0] === 403 && $pro->jobs($absent)[0] === 200);
check('absence stops start', $pro->jobs($start($id))[0] === 409);
$future = time() + 86400;
check('past proposal blocked', $cust->jobs($visit($id,'PROPOSE',1,time()-5))[0] === 409);
check('future proposal', $cust->jobs($visit($id,'PROPOSE',1,$future))[0] === 200);
check('cannot self accept or accept stale date', $cust->jobs($visit($id,'ACCEPT',2))[0] === 409 && $pro->jobs($visit($id,'ACCEPT',1))[0] === 409);
check('decline keeps absence', $pro->jobs($visit($id,'DECLINE',2))[0] === 200 && $pro->jobs($start($id))[0] === 409);
check('pro withdraws own proposal', $pro->jobs($visit($id,'PROPOSE',3,$future))[0] === 200 && $pro->jobs($visit($id,'WITHDRAW',4))[0] === 200);
check('other party accepts', $pro->jobs($visit($id,'PROPOSE',5,$future))[0] === 200 && $cust->jobs($visit($id,'ACCEPT',6))[0] === 200);
[, $list] = $cust->req('GET','/api/escrow_jobs.php');
$state = array_column($list['requests'], 'visit','id')[$id];
check('agreed UTC date, cleared issue', $state['issue'] === null && $state['revision'] === 7 && strtotime($state['at']) === $future);
check('no early start or no-show', $pro->jobs($start($id))[0] === 409 && $cust->jobs($visit($id,'PRO_ABSENT',7))[0] === 409);
$pdo->exec("UPDATE service_requests SET visit_at=UTC_TIMESTAMP() - INTERVAL 1 MINUTE WHERE id=$id");
check('start on agreed date, no later cancellation', $pro->jobs($start($id))[0] === 200 && $cust->jobs($visit($id,'CANCELLED',7))[0] === 409);
check('no charge on reschedule', $col("SELECT status FROM escrow_transactions WHERE service_request_id=$id") === 'HELD');
for ($i = 0; $i < 8; $i++) {
    $id = $new("race$i");
    $handles = [$cust->handle('POST','/api/escrow_jobs.php',$visit($id,'CANCELLED')),
                $worker->handle('POST','/api/escrow_jobs.php',$start($id))];
    $multi = curl_multi_init();
    foreach ($i % 2 ? array_reverse($handles) : $handles as $handle) {
        curl_multi_add_handle($multi, $handle);
    }
    do {
        $status = curl_multi_exec($multi, $active);
        if ($active) {
            curl_multi_select($multi, 0.2);
        }
    } while ($active && $status === CURLM_OK);
    $codes = array_map(fn ($h) => curl_getinfo($h,CURLINFO_RESPONSE_CODE), $handles);
    curl_multi_close($multi);
    $outcome = $col("SELECT CONCAT(escrow_status,'/',COALESCE(visit_issue,'')) FROM service_requests WHERE id=$id");
    check("race $i single outcome", ($codes === [200,409] && $outcome === 'FUNDS_HELD_IN_POOL/CANCELLED')
        || ($codes === [409,200] && $outcome === 'WORK_IN_PROGRESS/'), json_encode([$codes,$outcome]));
}
exit($fail ? 1 : 0);
