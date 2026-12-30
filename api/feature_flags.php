<?php
declare(strict_types=1);

/**
 * GET /api/feature_flags.php — read-only fail-closed feature flag snapshot.
 * Zero DB reads/writes, no secrets exposed.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/feature-flags.php';

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'GET') {
    json_response(['status' => 'error', 'message' => 'Yalnızca GET desteklenir.'], 405);
}

json_response([
    'status' => 'ok',
    'defaultsFailClosed' => true,
    'flags' => feature_flags_snapshot(),
]);
