<?php
declare(strict_types=1);

/**
 * GET /api/sounds.php — royalty-free workshop & sector sound catalog for Camera Studio.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/sounds.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'GET') {
    json_response(['status' => 'error', 'message' => 'Yalnızca GET desteklenir.'], 405);
}

json_response([
    'status' => 'ok',
    'sounds' => studio_sound_catalog(),
]);
