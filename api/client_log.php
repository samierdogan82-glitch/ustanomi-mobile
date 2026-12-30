<?php

declare(strict_types=1);

/**
 * POST /api/client_log.php — the app reports an uncaught error/crash.
 * No sign-in needed (crashes happen before login too) and no CSRF token
 * (a crashing app may not have one); abuse is bounded instead: 4 KB body,
 * 30 reports per 10 minutes per IP/user, one row per (error, version).
 * Body: {kind, message, stack?, appVersion, platform, osVersion?}
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/crash-reports.php';

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['success' => false, 'error' => 'METHOD_NOT_ALLOWED'], 405);
}

enforce_waf_rate_limit('client_log', 30, 600);
$check = crash_report_row(read_json_body(CRASH_BODY_MAX));
if (!$check['ok']) {
    json_response(['success' => false, 'error' => $check['error']], 422);
}
$userId = isset($_SESSION['user_id']) ? (int)$_SESSION['user_id'] : null;
try {
    crash_report_save(db(), $check['row'], $userId > 0 ? $userId : null);
} catch (Throwable $e) {
    error_log('client_log save failed: ' . get_debug_type($e));
    json_response(['success' => false, 'error' => 'NOT_STORED'], 503);
}
json_response(['success' => true]);
