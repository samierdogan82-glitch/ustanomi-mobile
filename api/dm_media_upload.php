<?php
declare(strict_types=1);

/**
 * Chat photo upload (multipart field `photo`). Checked like post photos
 * (magic bytes + finfo, 12 MB) and re-encoded to a JPEG of at most 1440 px
 * (EXIF / GPS dropped). Returns a single-use `mediaToken` that only this user
 * can send, as a PHOTO message, through api/dm_chat_escrow.php.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/photo-posts.php';
require_once __DIR__ . '/../includes/messaging.php';

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}
if (empty($_POST) && empty($_FILES) && (int)($_SERVER['CONTENT_LENGTH'] ?? 0) > 0) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf çok büyük.'], 413);
}

require_valid_csrf($_POST);
enforce_waf_rate_limit('dm_media_upload', 30, 3600);
$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);

if (!function_exists('imagecreatefromstring')) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf gönderimi şu an kullanılamıyor.'], 503);
}

try {
    $files = normalize_photo_files($_FILES['photo'] ?? null);
    if (count($files) !== 1) {
        throw new RuntimeException('Tek seferde bir fotoğraf gönderebilirsiniz.');
    }
    $jpeg = avatar_reencode(validate_uploaded_photo($files[0], 0), USTANOMI_PHOTO_MAX_SIDE);
    if ($jpeg === null) {
        throw new RuntimeException('Fotoğraf okunamadı.');
    }
} catch (RuntimeException $ex) {
    log_security_audit('DM_MEDIA_REJECTED', 'DM_MEDIA', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}

$dir = dirname(__DIR__) . '/uploads/' . USTANOMI_DM_MEDIA_DIR;
if (!is_dir($dir) && !mkdir($dir, 0750, true) && !is_dir($dir)) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf depolama alanı hazırlanamadı.'], 500);
}
$name = avatar_new_filename();
if (file_put_contents($dir . '/' . $name, $jpeg) === false) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf kaydedilemedi.'], 500);
}
@chmod($dir . '/' . $name, 0640);

try {
    db()->prepare('INSERT INTO dm_media_uploads (filename, uploader_user_id) VALUES (:f, :u)')
        ->execute([':f' => $name, ':u' => (int)$user['id']]);
} catch (Throwable $ex) {
    @unlink($dir . '/' . $name);
    json_response(['status' => 'error', 'message' => 'Fotoğraf kaydedilemedi.'], 500);
}

json_response(['status' => 'ok', 'mediaToken' => $name, 'mediaUrl' => dm_media_url($name)], 201);
