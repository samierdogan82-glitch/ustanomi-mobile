<?php
declare(strict_types=1);

/**
 * POST multipart/form-data — publish a showcase video to the talent feed.
 *
 * Fields: video (file, MP4/MOV/3GP, <= 100 MB), skillTitle (>= 4 chars),
 *         description, clusterCode, startingPriceTl, durationMs, category,
 *         poster (optional file, JPEG/PNG/WebP <= 2 MB; else ffmpeg extracts one).
 * Auth:   session cookie + X-CSRF-Token header (GET /api/csrf.php first).
 *
 * Server config: upload_max_filesize and post_max_size must be >= 100M.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/video-upload.php';
require_once __DIR__ . '/../includes/video-hls.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/sounds.php';
init_secure_session();

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

// A body over post_max_size arrives with empty $_POST/$_FILES: report it clearly.
if (empty($_POST) && empty($_FILES) && (int)($_SERVER['CONTENT_LENGTH'] ?? 0) > 0) {
    json_response(['status' => 'error', 'message' => 'Video en fazla 100 MB olabilir.'], 413);
}

require_valid_csrf($_POST);
enforce_honeypot_trap($_POST);
enforce_waf_rate_limit('talent_video_upload', 10, 3600);
$user = require_authenticated_user(['MASTER', 'CUSTOMER', 'ADMIN']);

$skillTitle  = trim((string)($_POST['skillTitle'] ?? ''));
$description = trim((string)($_POST['description'] ?? ''));
$clusterCode = strtoupper(trim((string)($_POST['clusterCode'] ?? 'HOME_TECH')));
$priceTl     = (float)($_POST['startingPriceTl'] ?? 0);
$durationMs  = filter_var($_POST['durationMs'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 0]]);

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
// Duration is reported by the device; 10 dk studio mode allows up to 600 s / 1024 MB.
$isLongMode    = is_int($durationMs) && $durationMs > USTANOMI_VIDEO_MAX_DURATION_MS;
$maxDurationMs = USTANOMI_LONG_VIDEO_MAX_DURATION_MS;
$maxVideoBytes = $isLongMode ? USTANOMI_LONG_VIDEO_MAX_BYTES : USTANOMI_VIDEO_MAX_BYTES;
if (is_int($durationMs) && $durationMs > $maxDurationMs) {
    json_response(['status' => 'error', 'message' => 'Video en fazla 10 dakika olabilir.'], 400);
}
// Optional trim (cut on the server with ffmpeg) and cover frame position,
// both in the original video's milliseconds.
try {
    $trim = parse_trim_range($_POST['trimStartMs'] ?? null, $_POST['trimEndMs'] ?? null);
} catch (RuntimeException $ex) {
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}
if ($trim !== null && ffmpeg_binary() === null) {
    json_response([
        'status'    => 'error',
        'errorCode' => 'TRIM_UNAVAILABLE',
        'message'   => 'Kırpma şu an kullanılamıyor. Videoyu kırpmadan paylaşabilirsiniz.',
    ], 503);
}
$coverMs = filter_var($_POST['coverMs'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 0, 'max_range' => 3_600_000]]);
if (empty($_FILES['video']) || !is_array($_FILES['video']) || is_array($_FILES['video']['name'] ?? null)) {
    json_response(['status' => 'error', 'message' => 'Lütfen tek bir video seçin.'], 400);
}

try {
    $video = validate_uploaded_video($_FILES['video'], $maxVideoBytes);
} catch (RuntimeException $ex) {
    log_security_audit('VIDEO_UPLOAD_REJECTED', 'TALENT_POST', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}

$poster = null;
if (!empty($_FILES['poster']) && is_array($_FILES['poster']) && (int)($_FILES['poster']['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_NO_FILE) {
    try {
        $poster = validate_uploaded_poster($_FILES['poster']);
        require_once __DIR__ . '/../includes/safe-image.php';
        $poster = sanitize_upload_image($_FILES['poster']['tmp_name'], $poster, USTANOMI_POSTER_MAX_BYTES);
    } catch (RuntimeException $ex) {
        json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
    }
}

$pdo = db();

// Same user, same bytes (and same trim): return the existing post instead of
// storing a duplicate. A different trim of the same source is a new clip.
$dedupeSha = $trim === null
    ? $video['sha256']
    : hash('sha256', $video['sha256'] . '|' . $trim['start'] . '-' . $trim['end']);
$dup = $pdo->prepare('SELECT id, video_filename, poster_filename, moderation_state FROM talent_posts WHERE author_user_id = :uid AND video_sha256 = :sha LIMIT 1');
$dup->execute([':uid' => $user['id'], ':sha' => $dedupeSha]);
$existing = $dup->fetch();
if ($existing && $existing['moderation_state'] === 'DELETED') {
    // Deleted earlier by its owner: the files are already quarantined, the
    // row only blocks the unique key. Sharing the same clip again is allowed.
    $pdo->prepare('DELETE FROM talent_posts WHERE id = :id AND author_user_id = :uid AND moderation_state = "DELETED"')
        ->execute([':id' => (int)$existing['id'], ':uid' => $user['id']]);
    log_security_audit('TALENT_POST_PURGED_FOR_REUPLOAD', 'TALENT_POST', (string)$existing['id']);
    $existing = false;
}
if ($existing) {
    json_response([
        'status'    => 'ok',
        'id'        => (int)$existing['id'],
        'video_url' => showcase_video_url((string)$existing['video_filename']),
        'posterUrl' => showcase_poster_url($existing['poster_filename'] !== null ? (string)$existing['poster_filename'] : null),
        'duplicate' => true,
        'message'   => 'Bu videoyu daha önce paylaşmıştınız.',
    ]);
}

$uploadDir = dirname(__DIR__) . '/uploads/videos';
if (!is_dir($uploadDir) && !mkdir($uploadDir, 0750, true) && !is_dir($uploadDir)) {
    json_response(['status' => 'error', 'message' => 'Video depolama alanı hazırlanamadı.'], 500);
}
$destPath = $uploadDir . '/' . $video['stored_filename'];
if (!move_uploaded_file((string)$_FILES['video']['tmp_name'], $destPath)) {
    json_response(['status' => 'error', 'message' => 'Video kaydedilemedi.'], 500);
}
@chmod($destPath, 0640);
if ($trim !== null) {
    if (!trim_video_file($destPath, $trim['start'], $trim['end'])) {
        @unlink($destPath);
        log_security_audit('VIDEO_TRIM_FAILED', 'TALENT_POST', null, ['start' => $trim['start'], 'end' => $trim['end']]);
        json_response(['status' => 'error', 'message' => 'Video kırpılamadı, lütfen tekrar deneyin.'], 500);
    }
    $video['size'] = (int)filesize($destPath);
    $durationMs    = $trim['end'] - $trim['start'];
}

// The server measures the clip itself (ffprobe); the device's number is only
// a preliminary duration check. Publishing requires a sanitized H.264/AAC MP4.
try {
    $measured = trusted_video_duration($destPath, is_int($durationMs) ? $durationMs : null,
        $maxDurationMs, 'Video en fazla 10 dakika olabilir.');
} catch (RuntimeException $ex) {
    @unlink($destPath);
    log_security_audit('VIDEO_UPLOAD_REJECTED', 'TALENT_POST', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}
$durationMs = $measured['duration_ms'];
$delivered  = make_video_streamable($destPath, $measured['probe']);
if ($delivered !== null) {
    $destPath = $uploadDir . '/' . $delivered['stored_filename'];
    $video['stored_filename'] = $delivered['stored_filename'];
    $video['mime']            = $delivered['mime'];
    $video['size']            = $delivered['size'];
} else {
    @unlink($destPath);
    log_security_audit('VIDEO_DELIVERY_FAILED', 'TALENT_POST', null, ['mime' => $video['mime']]);
    json_response(['status' => 'error', 'message' => 'Video güvenli biçimde işlenemedi.'], 503);
}

// Poster: the one the app sent, else a frame extracted with ffmpeg (if installed).
$posterDir = dirname(__DIR__) . '/uploads/posters';
$posterFilename = null;
if (is_dir($posterDir) || mkdir($posterDir, 0750, true) || is_dir($posterDir)) {
    if ($poster !== null) {
        $posterPath = $posterDir . '/' . $poster['stored_filename'];
        if (move_uploaded_file((string)$_FILES['poster']['tmp_name'], $posterPath)) {
            @chmod($posterPath, 0640);
            $posterFilename = $poster['stored_filename'];
        }
    } else {
        $candidate = bin2hex(random_bytes(16)) . '.jpg';
        // Chosen cover frame, shifted into the (possibly trimmed) clip.
        $atMs = is_int($coverMs) ? max(0, $coverMs - ($trim['start'] ?? 0)) : 500;
        if (generate_video_poster($destPath, $posterDir . '/' . $candidate, $atMs)) {
            $posterFilename = $candidate;
        }
    }
}

// The author's own handle, never one from the request.
$handle = author_handle(db(), (int)$user['id']);

try {
    $ins = $pdo->prepare(
        'INSERT INTO talent_posts (
            author_user_id, pro_handle, cluster_code, skill_title, description, starting_price_kurus,
            video_filename, video_mime, video_size_bytes, video_sha256, video_duration_ms, poster_filename,
            studio_json, sound_id, likes_count, work_requests_count, trending_score, created_at
         ) VALUES (
            :uid, :handle, :cluster, :title, :desc, :price,
            :file, :mime, :size, :sha, :duration, :poster,
            :studio, :sound, 0, 0, 150, NOW()
         )'
    );
    $ins->execute([
        ':uid'      => $user['id'],
        ':handle'   => $handle,
        ':cluster'  => $clusterCode,
        ':title'    => mb_substr($skillTitle, 0, 180),
        ':desc'     => mb_substr($description, 0, 1500),
        ':price'    => (int)round($priceTl * 100),
        ':file'     => $video['stored_filename'],
        ':mime'     => $video['mime'],
        ':size'     => $video['size'],
        ':sha'      => $dedupeSha,
        ':duration' => is_int($durationMs) ? $durationMs : null,
        ':poster'   => $posterFilename,
        ':studio'   => $studioMeta['studioJson'],
        ':sound'    => $studioMeta['soundId'],
    ]);
} catch (Throwable $ex) {
    @unlink($destPath); // keep disk and DB consistent
    if ($posterFilename !== null) {
        @unlink($posterDir . '/' . $posterFilename);
    }
    log_security_audit('VIDEO_UPLOAD_DB_FAILED', 'TALENT_POST', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => 'Video kaydedilemedi, lütfen tekrar deneyin.'], 500);
}

$newId = (int)$pdo->lastInsertId();
// Queue the HLS conversion (scripts/transcode-hls.php). The MP4 plays meanwhile.
if (hls_enabled()) {
    try {
        $pdo->prepare('UPDATE talent_posts SET hls_state = "PENDING" WHERE id = :id')->execute([':id' => $newId]);
    } catch (Throwable $ex) {
        error_log('hls queue: ' . get_debug_type($ex));
    }
}
after_post_created($pdo, $newId, (int)$user['id'], (string)($user['full_name'] ?? ''), $handle, $skillTitle . ' ' . $description);
log_security_audit('TALENT_VIDEO_SHARED', 'TALENT_POST', (string)$newId, ['size' => $video['size'], 'mime' => $video['mime']]);
$url = showcase_video_url($video['stored_filename']);
$posterUrl = showcase_poster_url($posterFilename);

json_response([
    'status'    => 'ok',
    'id'        => $newId,
    'video_url' => $url,
    'posterUrl' => $posterUrl,
    'talent'    => [
        'id'          => $newId,
        'videoUrl'    => $url,
        'posterUrl'   => $posterUrl,
        'proHandle'   => '@' . e($handle),
        'skillTitle'  => e(mb_substr($skillTitle, 0, 180)),
        'description' => e(mb_substr($description, 0, 1500)),
        'clusterCode' => e($clusterCode),
        'likesCount'  => 0,
    ],
    'message'   => 'Videonuz vitrine eklendi.',
], 201);
