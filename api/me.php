<?php
declare(strict_types=1);

/**
 * Current session.
 *   GET  /api/me.php                 -> 200 {user} or 401 when not signed in
 *   POST /api/me.php {action:logout} -> ends the session
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
init_secure_session();

$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

if ($method === 'POST') {
    $payload = read_json_body();
    require_valid_csrf($payload);
    if ((string)($payload['action'] ?? '') === 'logout') {
        $_SESSION = [];
        if (ini_get('session.use_cookies')) {
            $p = session_get_cookie_params();
            setcookie(session_name(), '', time() - 42000, $p['path'], $p['domain'], (bool)$p['secure'], (bool)$p['httponly']);
        }
        session_destroy();
        json_response(['status' => 'ok']);
    }
    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

if ($method !== 'GET') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$pdo  = db();
$q = $pdo->prepare(
    'SELECT u.phone, sp.handle, sp.profession_title, sp.city
     FROM users u LEFT JOIN pro_social_profiles sp ON sp.user_id = u.id WHERE u.id = :id'
);
$q->execute([':id' => $user['id']]);
$extra = $q->fetch() ?: [];
$phone = (string)($extra['phone'] ?? '');

json_response([
    'status' => 'ok',
    'user'   => [
        'id'               => (int)$user['id'],
        'fullName'         => e((string)$user['full_name']),
        'role'             => (string)$user['role'],
        'isVerifiedMaster' => (int)$user['is_verified_master'] === 1,
        'phoneMasked'      => $phone === '' ? null : e(substr($phone, 0, 6) . str_repeat('*', max(0, strlen($phone) - 8)) . substr($phone, -2)),
        'handle'           => $extra['handle'] !== null && $extra['handle'] !== '' ? '@' . e((string)$extra['handle']) : null,
        'professionTitle'  => e((string)($extra['profession_title'] ?? '')),
        'city'             => e((string)($extra['city'] ?? '')),
    ],
]);
