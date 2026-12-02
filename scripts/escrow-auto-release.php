<?php
declare(strict_types=1);

/**
 * Cron (e.g. hourly): releases jobs whose pro marked the work finished more
 * than ESCROW_AUTO_RELEASE_DAYS ago and that the customer neither approved
 * nor disputed. Same effect as the customer's approval: job
 * CUSTOMER_APPROVED_RELEASED, held payment RELEASED_TO_MASTER (payable),
 * both sides told. Disputed jobs are never touched.
 *   php scripts/escrow-auto-release.php [--dry-run]
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/escrow-jobs.php';
require_once __DIR__ . '/../includes/notifications.php';

$dry = in_array('--dry-run', $argv, true);
$pdo = db();
$due = $pdo->prepare("SELECT id FROM service_requests WHERE escrow_status = 'WORK_IN_PROGRESS'
    AND work_done_at IS NOT NULL AND work_done_at < UTC_TIMESTAMP() - INTERVAL :d DAY ORDER BY id LIMIT 500");
$due->bindValue(':d', ESCROW_AUTO_RELEASE_DAYS, PDO::PARAM_INT);
$due->execute();
$released = 0;
foreach ($due->fetchAll(PDO::FETCH_COLUMN) as $id) {
    $id = (int)$id;
    if ($dry) {
        echo "would release job $id\n";
        continue;
    }
    $pdo->beginTransaction();
    $lock = $pdo->prepare('SELECT id, customer_id, master_id, title, escrow_status FROM service_requests WHERE id = :id FOR UPDATE');
    $lock->execute([':id' => $id]);
    $req = $lock->fetch();
    if (!$req || $req['escrow_status'] !== 'WORK_IN_PROGRESS' || !can_transition_escrow('WORK_IN_PROGRESS', 'CUSTOMER_APPROVED_RELEASED')) {
        $pdo->rollBack();
        continue;
    }
    // An admin release/refund is waiting for its second approval: leave it to them.
    $open = $pdo->prepare("SELECT 1 FROM admin_dual_approvals WHERE service_request_id = :id AND status IN ('PENDING', 'EXECUTING') LIMIT 1");
    $open->execute([':id' => $id]);
    if ($open->fetchColumn()) {
        $pdo->rollBack();
        continue;
    }
    $pdo->prepare("UPDATE service_requests SET escrow_status = 'CUSTOMER_APPROVED_RELEASED', updated_at = NOW() WHERE id = :id")->execute([':id' => $id]);
    $pdo->prepare("UPDATE escrow_transactions SET status = 'RELEASED_TO_MASTER' WHERE service_request_id = :id AND status = 'HELD'")->execute([':id' => $id]);
    $pdo->commit();
    log_security_audit('ESCROW_AUTO_RELEASED', 'SERVICE_REQUEST', (string)$id, ['days' => ESCROW_AUTO_RELEASE_DAYS]);
    notify_marketplace($pdo, [(int)$req['customer_id'], (int)($req['master_id'] ?? 0)], 0, 'JOB_AUTO_RELEASED', [
        'jobTitle' => (string)$req['title'], 'jobCode' => (string)$id,
    ]);
    $released++;
}
echo $dry ? "dry run done\n" : "released $released\n";
