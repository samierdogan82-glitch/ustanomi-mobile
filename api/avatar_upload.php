<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/avatar.php';

/**
 * Profile photo.
 *   multipart `avatar` (JPEG/PNG/WebP, <= 5 MB): checked by magic bytes, then
 *     re-encoded to a <= 512px JPEG (EXIF/GPS dropped) under uploads/avatars/.
 *   JSON {action: "remove"}: deletes the photo.
 * Without GD the photo cannot be cleaned, so nothing is stored (503).
 */

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$isUpload = isset($_FILES['avatar']);
$payload = $isUpload ? null : read_json_body();
require_valid_csrf($payload);
$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
enforce_waf_rate_limit('avatar_upload', 20, 3600);

$pdo = db();
$dir = dirname(__DIR__) . '/uploads/' . AVATAR_DIR;
$current = $pdo->prepare('SELECT avatar_path FROM users WHERE id = :id');
$current->execute([':id' => $user['id']]);
$old = $current->fetchColumn();
$removeOld = static function () use ($old, $dir): void {
    if (is_string($old) && preg_match('/^[a-f0-9]{32}\.jpg$/', $old) === 1) {
        @unlink($dir . '/' . $old);
    }
};

if (!$isUpload) {
    if ((string)($payload['action'] ?? '') !== 'remove') {
        json_response(['status' => 'error', 'message' => 'Geçersiz işlem.'], 400);
    }
    $pdo->prepare('UPDATE users SET avatar_path = NULL WHERE id = :id')->execute([':id' => $user['id']]);
    $removeOld();
    log_security_audit('AVATAR_REMOVED', 'USER', (string)$user['id']);
    json_response(['status' => 'ok', 'avatarUrl' => null]);
}

if (!function_exists('imagecreatefromstring')) {
    log_security_audit('AVATAR_PROCESSING_UNAVAILABLE', 'USER', (string)$user['id']);
    json_response([
        'status'    => 'error',
        'errorCode' => 'AVATAR_PROCESSING_UNAVAILABLE',
        'message'   => 'Profil fotoğrafı şu anda yüklenemiyor.',
    ], 503);
}

try {
    validate_uploaded_file_magic($_FILES['avatar'], false, 5_242_880);
} catch (RuntimeException $e) {
    json_response(['status' => 'error', 'message' => 'Geçerli bir fotoğraf seçin (JPEG, PNG veya WebP, en fazla 5 MB).'], 400);
}
$jpeg = avatar_reencode((string)file_get_contents((string)$_FILES['avatar']['tmp_name']));
if ($jpeg === null) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf okunamadı.'], 400);
}

if (!is_dir($dir) && !mkdir($dir, 0755, true) && !is_dir($dir)) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf kaydedilemedi.'], 500);
}
$name = avatar_new_filename();
if (file_put_contents($dir . '/' . $name, $jpeg, LOCK_EX) === false) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf kaydedilemedi.'], 500);
}
$pdo->prepare('UPDATE users SET avatar_path = :p WHERE id = :id')->execute([':p' => $name, ':id' => $user['id']]);
$removeOld();
log_security_audit('AVATAR_UPDATED', 'USER', (string)$user['id']);
json_response(['status' => 'ok', 'avatarUrl' => avatar_public_url($name)]);
