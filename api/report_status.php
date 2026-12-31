<?php
declare(strict_types=1);

// POST keeps the reference out of URLs and access logs.
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/content-report.php';
init_secure_session();
header('Cache-Control: private, no-store');

if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    header('Allow: POST');
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}
$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('report_status', 60, 3600);
$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$id = report_number_id($payload['number'] ?? null);
if ($id === null) {
    json_response(['status' => 'error', 'message' => 'Bildirim numarasını kontrol et.'], 400);
}

try {
    $query = db()->prepare('SELECT status FROM moderation_reports WHERE id = ? AND reporter_user_id = ? LIMIT 1');
    $query->execute([$id, (int)$user['id']]);
    $state = report_public_state((string)$query->fetchColumn());
} catch (Throwable $error) {
    json_response(['status' => 'error', 'message' => 'Durum alınamadı. Tekrar dene.'], 503);
}
if ($state === null) {
    json_response(['status' => 'error', 'message' => 'Bildirim bulunamadı.'], 404);
}
json_response(['status' => 'ok', 'number' => 'BG-' . $id, 'state' => $state]);
