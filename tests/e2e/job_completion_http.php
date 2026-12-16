<?php
declare(strict_types=1);

/**
 * K15 over real HTTP against the isolated local e2e database:
 *  - a paid job that never started can be disputed by its customer,
 *  - only the assigned pro can say "işi bitirdim" (mark_done), once,
 *  - unanswered deliveries go to review with funds held.
 *   E2E_BASE=http://127.0.0.1:8766 E2E_TMP=C:/Projeler/.tmp DB_NAME=ustanomi_e2e \
 *   E2E_PHONES=... E2E_OTP=... php -d extension=curl tests/e2e/job_completion_http.php
 */

require_once __DIR__ . '/job_clients.php';

$run = bin2hex(random_bytes(3));

$col = fn (string $sql) => $pdo->query($sql)->fetchColumn();

// 1) Dispute before the work starts.
$j1 = job($pdo, $cust->id, $pro->id, 'FUNDS_HELD_IN_POOL', $run, 'nostart');
[$c, $j] = $pro->jobs(['action' => 'transition_escrow', 'request_id' => $j1, 'next_status' => 'DISPUTED',
    'reason_code' => 'NOT_STARTED', 'description' => 'E2E: usta gelmedi, test itirazı.']);
check('pro cannot dispute a job before start', $c === 409 || $c === 403, json_encode([$c, $j]));
[$c, $j] = $cust->jobs(['action' => 'transition_escrow', 'request_id' => $j1, 'next_status' => 'DISPUTED',
    'reason_code' => 'NOT_STARTED', 'description' => 'E2E: usta gelmedi, test itirazı.']);
check('customer disputes a never-started job', $c === 200 && $col("SELECT escrow_status FROM service_requests WHERE id = $j1") === 'DISPUTED', json_encode([$c, $j]));
check('dispute case opened, money still held', (int)$col("SELECT COUNT(*) FROM dispute_cases WHERE service_request_id = $j1") === 1
    && $col("SELECT status FROM escrow_transactions WHERE service_request_id = $j1") === 'HELD');

// 2) "İşi bitirdim".
$j2 = job($pdo, $cust->id, $pro->id, 'WORK_IN_PROGRESS', $run, 'done');
[$c] = $cust->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('customer cannot mark done', $c === 403 || $c === 404, (string)$c);
[$c] = $other->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('another pro gets 404', $c === 404, (string)$c);
[$c, $j] = $pro->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('assigned pro marks done', $c === 200 && $col("SELECT work_done_at IS NOT NULL FROM service_requests WHERE id = $j2") == 1, json_encode([$c, $j]));
$first = $col("SELECT work_done_at FROM service_requests WHERE id = $j2");
[$c] = $pro->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('marking twice keeps the first time, one notification', $c === 200 && $col("SELECT work_done_at FROM service_requests WHERE id = $j2") === $first
    && (int)$col("SELECT COUNT(*) FROM user_notifications WHERE user_id = {$cust->id} AND title = 'Uzman işi bitirdiğini bildirdi' AND body LIKE '%E2E done $run%'") === 1);
[$c] = $pro->jobs(['action' => 'mark_done', 'request_id' => $j1]);
check('cannot mark a disputed job done', $c === 409, (string)$c);
[$c, $list] = $cust->req('GET', '/api/escrow_jobs.php');
$row = null;
foreach ((array)($list['requests'] ?? []) as $r) {
    if ((int)($r['id'] ?? 0) === $j2) {
        $row = $r;
    }
}
check('GET shows work_done_at and review_after_days', is_array($row) && !empty($row['work_done_at']) && (int)($row['review_after_days'] ?? 0) === ESCROW_REVIEW_AFTER_DAYS, json_encode($row));

// T25: clock boundary, already disputed, pending refund, repeat run.
$early = job($pdo, $cust->id, $pro->id, 'WORK_IN_PROGRESS', $run, 'early');
$pdo->exec("UPDATE service_requests SET work_done_at = UTC_TIMESTAMP() - INTERVAL 7 DAY + INTERVAL 5 MINUTE WHERE id = $early");
$pdo->exec("UPDATE service_requests SET work_done_at = UTC_TIMESTAMP() - INTERVAL 8 DAY WHERE id = $j1");
$j3 = job($pdo, $cust->id, $pro->id, 'WORK_IN_PROGRESS', $run, 'held');
$pdo->prepare('UPDATE service_requests SET work_done_at = UTC_TIMESTAMP() - INTERVAL :d DAY WHERE id IN (:a, :b)')
    ->execute([':d' => ESCROW_REVIEW_AFTER_DAYS + 1, ':a' => $j2, ':b' => $j3]);
if (!$col('SELECT COUNT(*) FROM admin_users')) {
    $pdo->exec("INSERT INTO admin_users (email, password_hash, full_name, is_active) VALUES ('test@example.invalid', 'disabled', 'Test', 0)");
}
$adm = (int)$col('SELECT id FROM admin_users ORDER BY id LIMIT 1');
$pdo->prepare("INSERT INTO admin_dual_approvals (action_type, service_request_id, amount_kurus, pro_net_kurus, platform_fee_kurus, customer_refund_kurus, requested_by_admin_id, reason, idempotency_key, status)
    VALUES ('ESCROW_REFUND', :r, 50000, 0, 0, 50000, :a, 'E2E: bekleyen iade.', :k, 'PENDING')")
    ->execute([':r' => $j3, ':a' => $adm, ':k' => "e2e-held-$run"]);
$cmd = [PHP_BINARY, 'scripts/escrow-auto-release.php'];
function run_review(array $cmd): void
{
    $process = proc_open($cmd, [], $pipes, dirname(__DIR__, 2));
    check('review command succeeds', is_resource($process) && proc_close($process) === 0);
}
run_review([...$cmd, '--dry-run']);
check('dry-run does not queue', !$col("SELECT review_requested_at FROM service_requests WHERE id = $j2"));
run_review($cmd);
run_review($cmd);
check('before day seven no review', !$col("SELECT review_requested_at FROM service_requests WHERE id = $early"));
check('unanswered job queued without approval', (bool)$col("SELECT review_requested_at FROM service_requests WHERE id = $j2")
    && $col("SELECT escrow_status FROM service_requests WHERE id = $j2") === 'WORK_IN_PROGRESS'
    && $col("SELECT status FROM escrow_transactions WHERE service_request_id = $j2") === 'HELD');
check('one reminder for the customer', (int)$col("SELECT COUNT(*) FROM user_notifications WHERE user_id = {$cust->id} AND title = 'Teslim inceleme bekliyor' AND body LIKE '%E2E done $run%'") === 1);
check('no reminder for disputed, early or pending jobs', !(int)$col("SELECT COUNT(*) FROM service_requests WHERE id IN ($early,$j1,$j3) AND review_requested_at IS NOT NULL"));
check('job with a pending admin refund is left alone', $col("SELECT escrow_status FROM service_requests WHERE id = $j3") === 'WORK_IN_PROGRESS'
    && $col("SELECT status FROM escrow_transactions WHERE service_request_id = $j3") === 'HELD');
check('disputed job is never auto-released', $col("SELECT escrow_status FROM service_requests WHERE id = $j1") === 'DISPUTED');
$pdo->prepare("UPDATE admin_dual_approvals SET status = 'REJECTED' WHERE idempotency_key = :k")->execute([':k' => "e2e-held-$run"]);

[$c] = $cust->jobs(['action' => 'transition_escrow', 'request_id' => $j2, 'next_status' => 'CUSTOMER_APPROVED_RELEASED']);
check('explicit approval after reminder releases held funds', $c === 200
    && $col("SELECT status FROM escrow_transactions WHERE service_request_id = $j2") === 'RELEASED_TO_MASTER');
echo "\n" . ($fail === 0 ? 'All tests passed.' : "$fail test(s) failed.") . "\n";
exit($fail === 0 ? 0 : 1);
