<?php
declare(strict_types=1);

require_once __DIR__ . '/../includes/pro-public.php';
require_once __DIR__ . '/../includes/rate-limit.php';

header('Cache-Control: no-store');
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'GET') {
    header('Allow: GET');
    json_response(['error' => 'METHOD_NOT_ALLOWED'], 405);
}

$handle = public_pro_handle($_GET['handle'] ?? null);
if ($handle === null) {
    json_response(['error' => 'NOT_FOUND'], 404);
}

try {
    $pdo = db();
    // Use the shared counter without starting a session or setting a cookie.
    $subject = rate_limit_subject(null, rate_limit_client_ip($_SERVER));
    $now = time();
    $window = rate_limit_window_start($now, 60);
    if (rate_limit_hit($pdo, 'pro_public', $subject, $window) > 60) {
        header('Retry-After: ' . ($window + 60 - $now));
        json_response(['error' => 'RATE_LIMIT_EXCEEDED'], 429);
    }
    rate_limit_gc($pdo);
    $profile = public_pro_find($pdo, $handle);
} catch (PDOException) {
    json_response(['error' => 'UNAVAILABLE'], 503);
}
if ($profile === null) {
    json_response(['error' => 'NOT_FOUND'], 404);
}
json_response($profile);
