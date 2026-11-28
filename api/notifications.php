<?php
declare(strict_types=1);

/**
 * In-app notification inbox and push device registration.
 *
 * GET  ?action=list                         -> latest 50 + unreadCount (+ unread DMs)
 * POST {action: "read", id}                 -> mark one read (own only)
 * POST {action: "read_all"}                 -> mark all read
 * POST {action: "register_device", platform: ANDROID|IOS|WEB, token}
 * POST {action: "unregister_device", token}
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/notifications.php';

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$uid    = (int)$user['id'];
$pdo    = db();

if ($method === 'GET') {
    $q = $pdo->prepare(
        'SELECT id, notif_type, title, body, deep_link, is_read, created_at
         FROM user_notifications WHERE user_id = :u ORDER BY id DESC LIMIT 50'
    );
    $q->execute([':u' => $uid]);
    $items = array_map(static fn(array $r): array => [
        'id'        => (int)$r['id'],
        'type'      => (string)$r['notif_type'],
        'title'     => e((string)$r['title']),
        'body'      => e((string)$r['body']),
        'deepLink'  => (string)$r['deep_link'],
        'isRead'    => (int)$r['is_read'] === 1,
        'createdAt' => (string)$r['created_at'],
    ], $q->fetchAll());

    $c = $pdo->prepare('SELECT COUNT(*) FROM user_notifications WHERE user_id = :u AND is_read = 0');
    $c->execute([':u' => $uid]);

    json_response(['status' => 'ok', 'notifications' => $items, 'unreadCount' => (int)$c->fetchColumn()]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
$action = (string)($payload['action'] ?? '');

if ($action === 'read') {
    // user_id in the WHERE: nobody can mark someone else's notification.
    $pdo->prepare('UPDATE user_notifications SET is_read = 1 WHERE id = :id AND user_id = :u')
        ->execute([':id' => (int)($payload['id'] ?? 0), ':u' => $uid]);
    json_response(['status' => 'ok']);
}

if ($action === 'read_all') {
    $pdo->prepare('UPDATE user_notifications SET is_read = 1 WHERE user_id = :u AND is_read = 0')
        ->execute([':u' => $uid]);
    json_response(['status' => 'ok']);
}

if ($action === 'register_device' || $action === 'unregister_device') {
    enforce_waf_rate_limit('push_register', 20, 3600);
    $token = trim((string)($payload['token'] ?? ''));
    if (preg_match('/^[A-Za-z0-9:_\-.]{20,255}$/', $token) !== 1) {
        json_response(['status' => 'error', 'message' => 'Geçersiz cihaz anahtarı.'], 400);
    }
    if ($action === 'unregister_device') {
        $pdo->prepare('DELETE FROM device_push_tokens WHERE token = :t AND user_id = :u')
            ->execute([':t' => $token, ':u' => $uid]);
        json_response(['status' => 'ok']);
    }
    $platform = strtoupper((string)($payload['platform'] ?? ''));
    if (!in_array($platform, ['ANDROID', 'IOS', 'WEB'], true)) {
        json_response(['status' => 'error', 'message' => 'Geçersiz platform.'], 400);
    }
    // A token belongs to one device: re-registering moves it to the current user.
    $pdo->prepare(
        'INSERT INTO device_push_tokens (user_id, platform, token) VALUES (:u, :p, :t)
         ON DUPLICATE KEY UPDATE user_id = VALUES(user_id), platform = VALUES(platform)'
    )->execute([':u' => $uid, ':p' => $platform, ':t' => $token]);
    json_response(['status' => 'ok']);
}

json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
