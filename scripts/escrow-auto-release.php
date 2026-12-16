<?php
declare(strict_types=1);

/**
 * Legacy cron path retained for existing schedules. Queue unanswered deliveries
 * for staff review and remind the customer. Never approve or transfer funds.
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
$eligible = "r.escrow_status = 'WORK_IN_PROGRESS' AND r.review_requested_at IS NULL
    AND r.work_done_at <= UTC_TIMESTAMP() - INTERVAL :days DAY
    AND NOT EXISTS (SELECT 1 FROM admin_dual_approvals a WHERE a.service_request_id = r.id
        AND a.status IN ('PENDING', 'EXECUTING'))";
$due = $pdo->prepare("SELECT r.id FROM service_requests r WHERE $eligible ORDER BY r.work_done_at, r.id LIMIT 500");
$due->bindValue(':days', ESCROW_REVIEW_AFTER_DAYS, PDO::PARAM_INT);
$due->execute();
$lock = $pdo->prepare("SELECT r.customer_id, r.title FROM service_requests r WHERE r.id = :id AND $eligible FOR UPDATE");
$mark = $pdo->prepare('UPDATE service_requests SET review_requested_at = UTC_TIMESTAMP() WHERE id = :id');
$remind = $pdo->prepare("INSERT INTO user_notifications (user_id, notif_type, title, body, deep_link)
    VALUES (:customer, :type, :title, :body, :link)");
$count = 0;
foreach ($due->fetchAll(PDO::FETCH_COLUMN) as $id) {
    $id = (int)$id;
    if ($dry) {
        echo "would queue job $id for review\n";
        continue;
    }
    $pdo->beginTransaction();
    try {
        // Recheck after locking, including another worker's successful run.
        $lock->execute([':id' => $id, ':days' => ESCROW_REVIEW_AFTER_DAYS]);
        $job = $lock->fetch();
        if (!$job) {
            $pdo->rollBack();
            continue;
        }
        $n = marketplace_notification('JOB_REVIEW_DUE', ['jobTitle' => $job['title']]);
        // A failed reminder must roll back the marker so the next run can retry.
        $remind->execute([':customer' => $job['customer_id'], ':type' => $n['type'],
            ':title' => $n['title'], ':body' => mb_substr($n['body'], 0, 255), ':link' => $n['deepLink']]);
        push_enqueue($pdo, (int)$pdo->lastInsertId(), (int)$job['customer_id']);
        $mark->execute([':id' => $id]);
        $pdo->commit();
        $count++;
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
}
echo $dry ? "dry run done\n" : "queued for review $count\n";
