<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';

/**
 * App crash reports (crash_reports, written by api/client_log.php).
 * Read-only: GET ?action=list -> rows grouped by error across versions,
 * most frequent in the last 30 days first. errors.view (SUPER_ADMIN).
 */
admin_endpoint_headers();
if (admin_method() !== 'GET') {
    json_response(['success' => false, 'error' => 'METHOD_NOT_ALLOWED'], 405);
}
$action = admin_action();
$pdo = db();

if ($action === 'list') {
    require_admin_permission('errors.view');
    $stmt = $pdo->prepare(
        "SELECT fingerprint, MAX(kind) AS kind, MAX(message) AS message, SUM(occurrences) AS occurrences,
                GROUP_CONCAT(DISTINCT app_version ORDER BY app_version SEPARATOR ', ') AS versions,
                GROUP_CONCAT(DISTINCT platform ORDER BY platform SEPARATOR ', ') AS platforms,
                COUNT(DISTINCT last_user_id) AS users, MIN(first_seen_at) AS first_seen_at, MAX(last_seen_at) AS last_seen_at
         FROM crash_reports
         WHERE last_seen_at >= (CURRENT_TIMESTAMP - INTERVAL 30 DAY)
         GROUP BY fingerprint
         ORDER BY occurrences DESC, last_seen_at DESC
         LIMIT 200"
    );
    $stmt->execute();
    json_response(['success' => true, 'rows' => $stmt->fetchAll()]);
}

if ($action === 'detail') {
    require_admin_permission('errors.view');
    $fp = (string)($_GET['fingerprint'] ?? '');
    if (!preg_match('/^[0-9a-f]{64}$/', $fp)) {
        json_response(['success' => false, 'error' => 'INVALID_FINGERPRINT'], 422);
    }
    $stmt = $pdo->prepare(
        'SELECT app_version, platform, os_version, occurrences, stack, first_seen_at, last_seen_at
         FROM crash_reports WHERE fingerprint = :fp ORDER BY last_seen_at DESC LIMIT 20'
    );
    $stmt->execute([':fp' => $fp]);
    json_response(['success' => true, 'rows' => $stmt->fetchAll()]);
}

json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
