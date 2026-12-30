<?php
declare(strict_types=1);

/**
 * Photo post upload (multipart): photos[0..9] + skillTitle, description,
 * clusterCode, startingPriceTl. Every photo is checked (magic bytes + finfo)
 * and re-encoded to a JPEG at most 1440 px (EXIF / GPS dropped). The first
 * photo is also stored as the post's poster so every grid keeps working.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/photo-posts.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/sounds.php';

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}
if (empty($_POST) && empty($_FILES) && (int)($_SERVER['CONTENT_LENGTH'] ?? 0) > 0) {
    json_response(['status' => 'error', 'message' => 'Fotoğraflar çok büyük.'], 413);
}

require_valid_csrf($_POST);
enforce_honeypot_trap($_POST);
enforce_waf_rate_limit('talent_photo_upload', 20, 3600);
$user = require_authenticated_user(['MASTER', 'CUSTOMER', 'ADMIN']);

$skillTitle  = trim((string)($_POST['skillTitle'] ?? ''));
$description = trim((string)($_POST['description'] ?? ''));
$clusterCode = strtoupper(trim((string)($_POST['clusterCode'] ?? 'HOME_TECH')));
$priceTl     = (float)($_POST['startingPriceTl'] ?? 0);

if (mb_strlen($skillTitle) < 4) {
    json_response(['status' => 'error', 'message' => 'Başlık en az 4 karakter olmalıdır.'], 400);
}
if (preg_match('/^[A-Z_]{3,40}$/', $clusterCode) !== 1) {
    json_response(['status' => 'error', 'message' => 'Geçersiz kategori.'], 400);
}
if (!is_finite($priceTl) || $priceTl < 0 || $priceTl > 10_000_000) {
    json_response(['status' => 'error', 'message' => 'Geçersiz başlangıç fiyatı.'], 400);
}
try {
    $studioMeta = validate_studio_metadata($_POST['studio'] ?? null, $_POST['soundId'] ?? null);
} catch (InvalidArgumentException $ex) {
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}
// Retry / double tap: the same request id returns the post already made.
$clientRequestId = trim((string)($_POST['clientRequestId'] ?? ''));
if ($clientRequestId !== '' && preg_match('/^[A-Za-z0-9_-]{8,64}$/', $clientRequestId) !== 1) {
    json_response(['status' => 'error', 'message' => 'Geçersiz istek kimliği.'], 400);
}
if ($clientRequestId !== '') {
    $same = db()->prepare('SELECT id FROM talent_posts WHERE author_user_id = :u AND client_request_id = :r LIMIT 1');
    $same->execute([':u' => $user['id'], ':r' => $clientRequestId]);
    $sameId = (int)($same->fetchColumn() ?: 0);
    if ($sameId > 0) {
        json_response(['status' => 'ok', 'id' => $sameId, 'duplicate' => true, 'message' => 'Bu paylaşım zaten yapıldı.']);
    }
}
if (!function_exists('imagecreatefromstring')) {
    json_response(['status' => 'error', 'message' => 'Fotoğraf paylaşımı şu an kullanılamıyor.'], 503);
}

// Check every photo before writing anything.
try {
    $files = normalize_photo_files($_FILES['photos'] ?? null);
    $jpegs = [];
    foreach ($files as $i => $f) {
        $jpeg = avatar_reencode(validate_uploaded_photo($f, $i), USTANOMI_PHOTO_MAX_SIDE);
        if ($jpeg === null) {
            throw new RuntimeException(($i + 1) . '. fotoğraf okunamadı.');
        }
        $jpegs[] = $jpeg;
    }
} catch (RuntimeException $ex) {
    log_security_audit('PHOTO_UPLOAD_REJECTED', 'TALENT_POST', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}

$root      = dirname(__DIR__) . '/uploads';
$photoDir  = $root . '/' . USTANOMI_PHOTO_DIR;
$posterDir = $root . '/posters';
foreach ([$photoDir, $posterDir] as $dir) {
    if (!is_dir($dir) && !mkdir($dir, 0750, true) && !is_dir($dir)) {
        json_response(['status' => 'error', 'message' => 'Fotoğraf depolama alanı hazırlanamadı.'], 500);
    }
}

// Write the files; on any failure remove what was written.
$written = [];
$stored  = [];
foreach ($jpegs as $jpeg) {
    $name = avatar_new_filename();
    if (file_put_contents($photoDir . '/' . $name, $jpeg) === false) {
        array_map('unlink', $written);
        json_response(['status' => 'error', 'message' => 'Fotoğraflar kaydedilemedi.'], 500);
    }
    @chmod($photoDir . '/' . $name, 0640);
    $written[] = $photoDir . '/' . $name;
    $dims      = @getimagesizefromstring($jpeg) ?: [0, 0];
    $stored[]  = ['file' => $name, 'w' => (int)$dims[0], 'h' => (int)$dims[1]];
}
$posterName = avatar_new_filename();
if (@copy($photoDir . '/' . $stored[0]['file'], $posterDir . '/' . $posterName)) {
    @chmod($posterDir . '/' . $posterName, 0640);
    $written[] = $posterDir . '/' . $posterName;
} else {
    $posterName = null;
}

// The author's own handle, never one from the request.
$handle = author_handle(db(), (int)$user['id']);

$pdo = db();
try {
    $pdo->beginTransaction();
    $pdo->prepare(
        'INSERT INTO talent_posts (
            author_user_id, pro_handle, cluster_code, media_type, skill_title, description, starting_price_kurus,
            poster_filename, studio_json, sound_id, client_request_id, likes_count, work_requests_count, trending_score, created_at
         ) VALUES (
            :uid, :handle, :cluster, "PHOTO", :title, :desc, :price,
            :poster, :studio, :sound, :req, 0, 0, 150, NOW()
         )'
    )->execute([
        ':req'     => $clientRequestId === '' ? null : $clientRequestId,
        ':uid'     => $user['id'],
        ':handle'  => $handle,
        ':cluster' => $clusterCode,
        ':title'   => mb_substr($skillTitle, 0, 180),
        ':desc'    => mb_substr($description, 0, 1500),
        ':price'   => (int)round($priceTl * 100),
        ':poster'  => $posterName,
        ':studio'  => $studioMeta['studioJson'],
        ':sound'   => $studioMeta['soundId'],
    ]);
    $postId = (int)$pdo->lastInsertId();
    $ins = $pdo->prepare('INSERT INTO talent_post_photos (talent_post_id, position, filename, width, height) VALUES (:p, :i, :f, :w, :h)');
    foreach ($stored as $i => $s) {
        $ins->execute([':p' => $postId, ':i' => $i, ':f' => $s['file'], ':w' => min(65535, $s['w']), ':h' => min(65535, $s['h'])]);
    }
    $pdo->commit();
} catch (Throwable $ex) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    array_map('unlink', $written);
    log_security_audit('PHOTO_UPLOAD_DB_FAILED', 'TALENT_POST', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => 'Fotoğraflar kaydedilemedi, lütfen tekrar deneyin.'], 500);
}

after_post_created($pdo, $postId, (int)$user['id'], (string)($user['full_name'] ?? ''), $handle, $skillTitle . ' ' . $description);
log_security_audit('TALENT_PHOTO_SHARED', 'TALENT_POST', (string)$postId, ['count' => count($stored)]);

json_response([
    'status' => 'ok',
    'id'     => $postId,
    'talent' => [
        'id'          => $postId,
        'mediaType'   => 'PHOTO',
        'photos'      => array_map(static fn(array $s): ?string => photo_public_url($s['file']), $stored),
        'posterUrl'   => showcase_poster_url($posterName),
        'proHandle'   => '@' . e($handle),
        'skillTitle'  => e(mb_substr($skillTitle, 0, 180)),
        'description' => e(mb_substr($description, 0, 1500)),
        'clusterCode' => e($clusterCode),
        'likesCount'  => 0,
    ],
    'message' => 'Fotoğraflarınız vitrine eklendi.',
], 201);
