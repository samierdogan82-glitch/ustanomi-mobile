<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/service-support.php';

init_secure_session();
$method = strtoupper($_SERVER['REQUEST_METHOD'] ?? '');
if (!in_array($method, ['GET', 'POST'], true)) {
    json_response(['message' => 'Geçersiz yöntem.'], 405);
}
$post = $method === 'POST';
$input = $post ? read_json_body() : $_GET;
if ($post) {
    require_valid_csrf($input);
}
$user = require_authenticated_user(['CUSTOMER', 'MASTER']);
$uid = (int)$user['id'];
$id = filter_var($input['jobId'] ?? null, FILTER_VALIDATE_INT);
$kind = $input['kind'] ?? '';
$previous = $input['previousId'] ?? 0;
if (!$id || $id < 0 || ($post && (!is_string($kind) || !isset(SERVICE_SUPPORT[$kind])
    || !is_int($previous) || $previous < 0))) {
    json_response(['message' => 'İş veya başvuru türü geçersiz.'], 400);
}
$pdo = db();
try {
    $pdo->beginTransaction();
    $q = $pdo->prepare('SELECT r.id, a.snapshot_json FROM service_requests r
        LEFT JOIN checkout_agreements a ON a.service_request_id = r.id
        WHERE r.id = ? AND (r.customer_id = ? OR r.master_id = ?)' . ($post ? ' FOR UPDATE' : ''));
    $q->execute([$id, $uid, $uid]);
    $job = $q->fetch();
    if (!$job) {
        $pdo->rollBack();
        json_response(['message' => 'İş bulunamadı.'], 404);
    }
    $rows = support_history($pdo, $id, $uid);
    if ($post) {
        $latest = null;
        foreach ($rows as $row) {
            if ($row['kind'] === $kind) {
                $latest = $row;
                break;
            }
        }
        // Retries (including delayed ones after closure) return the current state.
        if (($latest === null || $latest['resolved_at'] !== null) && (int)($latest['id'] ?? 0) === $previous) {
            $pdo->prepare('INSERT INTO service_support_cases (job_id,reporter_id,kind,previous_id) VALUES (?,?,?,?)')
                ->execute([$id, $uid, $kind, $previous]);
            $rows = support_history($pdo, $id, $uid);
        }
    }
    $pdo->commit();
    json_response(['success' => true, 'cases' => $rows, 'categories' => SERVICE_SUPPORT]
        + support_summary($job['snapshot_json']));
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    json_response(['message' => 'Destek kaydı alınamadı.'], 500);
}
