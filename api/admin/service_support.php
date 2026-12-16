<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/service-support.php';

admin_endpoint_headers();
$admin = require_admin_permission('support.resolve');
$pdo = db();
if (admin_method() === 'GET') {
    $q = $pdo->prepare("SELECT s.id, s.job_id, s.kind, s.opened_at, a.snapshot_json,
            IF(s.reporter_id = r.customer_id, 'Müşteri', 'Usta') AS reporter
        FROM service_support_cases s JOIN service_requests r ON r.id = s.job_id
        LEFT JOIN checkout_agreements a ON a.service_request_id = r.id
        WHERE s.resolved_at IS NULL AND r.customer_id <> ? AND COALESCE(r.master_id,0) <> ?
        ORDER BY (s.kind = 'INJURY') DESC, s.id ASC LIMIT 100");
    $uid = $admin['linked_user_id'] ?? -1;
    $q->execute([$uid, $uid]);
    $rows = [];
    foreach ($q as $row) {
        $summary = support_summary($row['snapshot_json']);
        unset($row['snapshot_json']);
        [$row['title'], $row['resolution']] = SERVICE_SUPPORT[$row['kind']];
        $rows[] = $row + $summary;
    }
    json_response(['success' => true, 'rows' => $rows]);
}
if (admin_method() !== 'POST') {
    json_response(['success' => false], 405);
}
require_admin_csrf($admin);
$body = read_json_body();
$id = $body['caseId'] ?? null;
if (!is_int($id) || $id <= 0 || ($body['confirmed'] ?? null) !== true) {
    json_response(['success' => false, 'message' => 'Sonucu doğrulayın.'], 400);
}
try {
    $pdo->beginTransaction();
    $q = $pdo->prepare('SELECT s.kind, s.resolved_at, r.customer_id, r.master_id
        FROM service_support_cases s JOIN service_requests r ON r.id = s.job_id WHERE s.id = ? FOR UPDATE');
    $q->execute([$id]);
    $row = $q->fetch();
    if (!$row || $row['kind'] !== ($body['kind'] ?? null)) {
        $pdo->rollBack();
        json_response(['success' => false, 'message' => 'Destek kaydı eşleşmedi.'], 409);
    }
    admin_assert_not_party($admin, [$row['customer_id'], $row['master_id']]);
    if ($row['resolved_at'] === null) {
        $outcome = $row['kind'] === 'INJURY' ? 'SAFETY_HANDOFF' : 'REMEDY_CONFIRMED';
        $pdo->prepare('UPDATE service_support_cases SET outcome = ?, resolved_at = NOW(), resolved_by = ? WHERE id = ?')
            ->execute([$outcome, $admin['id'], $id]);
        admin_audit($admin, 'SUPPORT_RESOLVED', 'SERVICE_SUPPORT', (string)$id, null,
            ['outcome' => $outcome], 'Destek sonucu doğrulandı.');
    }
    $pdo->commit();
    json_response(['success' => true]);
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    json_response(['success' => false, 'message' => 'Destek kaydı kapatılamadı.'], 500);
}
