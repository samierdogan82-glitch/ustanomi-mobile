<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';

init_secure_session();
require_authenticated_user(['MASTER', 'CUSTOMER', 'ADMIN']);
if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    require_valid_csrf(read_json_body());
}

// Pilot: no connectors, simulated imports or connection writes.
json_response([
    'success' => false,
    'errorCode' => 'SOCIAL_SYNC_DISABLED',
    'message' => 'Harici mağaza eşitlemesi pilotta kapalı.',
], 403);
