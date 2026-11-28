<?php
declare(strict_types=1);

/**
 * Stories: 24-hour photo/video posts by pros.
 *
 * GET  ?action=feed                     -> active stories grouped by pro, with seen state
 * GET  ?action=pro&proUserId=N          -> one pro's active stories
 * POST multipart {action: create, media (file), caption, durationMs}   pros only
 * POST JSON {action: view, storyId}     -> mark seen (auth)
 * POST JSON {action: delete, storyId}   -> own story only
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/stories.php';
require_once __DIR__ . '/../includes/social.php';
init_secure_session();

$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$pdo    = db();
$viewer = (int)($_SESSION['user_id'] ?? 0);

const STORY_FEED_SQL = 'SELECT s.id, s.pro_user_id, s.media_type, s.media_filename, s.duration_ms, s.caption,
            s.created_at, s.expires_at, u.full_name, u.is_verified_master, sp.handle,
            CASE WHEN v.story_id IS NULL THEN 0 ELSE 1 END AS seen
     FROM pro_stories s
     JOIN users u ON u.id = s.pro_user_id AND u.is_suspended = 0
     LEFT JOIN pro_social_profiles sp ON sp.user_id = s.pro_user_id
     LEFT JOIN story_views v ON v.story_id = s.id AND v.viewer_user_id = :viewer
     WHERE s.moderation_state = "VISIBLE" AND s.expires_at > UTC_TIMESTAMP()';

function story_rows_with_urls(array $rows): array
{
    foreach ($rows as &$r) {
        $r['media_url'] = story_media_url((string)$r['media_filename']);
        unset($r['media_filename']);
    }
    return $rows;
}

if ($method === 'GET') {
    $action = (string)($_GET['action'] ?? 'feed');
    // Signed-in viewers never see stories of pros they blocked or who blocked them.
    $blockSql    = $viewer > 0 ? ' AND ' . blocked_filter_sql('s.pro_user_id', ':me') : '';
    $blockParams = $viewer > 0 ? [':me' => $viewer] : [];

    if ($action === 'feed') {
        $stmt = $pdo->prepare(STORY_FEED_SQL . $blockSql . ' ORDER BY s.created_at ASC LIMIT 500');
        $stmt->execute([':viewer' => $viewer] + $blockParams);
        json_response(['status' => 'ok', 'groups' => story_groups(story_rows_with_urls($stmt->fetchAll()), $viewer)]);
    }

    if ($action === 'pro') {
        $proId = filter_var($_GET['proUserId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
        if ($proId === false || $proId === null) {
            json_response(['status' => 'error', 'message' => 'Geçersiz usta.'], 400);
        }
        $stmt = $pdo->prepare(STORY_FEED_SQL . $blockSql . ' AND s.pro_user_id = :pro ORDER BY s.created_at ASC LIMIT 50');
        $stmt->execute([':viewer' => $viewer, ':pro' => (int)$proId] + $blockParams);
        $groups = story_groups(story_rows_with_urls($stmt->fetchAll()), $viewer);
        json_response(['status' => 'ok', 'group' => $groups[0] ?? null]);
    }

    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

// Multipart create vs JSON actions.
$isMultipart = str_starts_with((string)($_SERVER['CONTENT_TYPE'] ?? ''), 'multipart/form-data');
$payload     = $isMultipart ? $_POST : read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$uid    = (int)$user['id'];
$action = (string)($payload['action'] ?? ($isMultipart ? 'create' : ''));

if ($action === 'view') {
    $storyId = filter_var($payload['storyId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    if ($storyId === false || $storyId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz hikâye.'], 400);
    }
    // INSERT ... SELECT: only visible, unexpired stories get a view row.
    $pdo->prepare(
        'INSERT IGNORE INTO story_views (story_id, viewer_user_id)
         SELECT id, :u FROM pro_stories WHERE id = :id AND moderation_state = "VISIBLE" AND expires_at > UTC_TIMESTAMP()'
    )->execute([':u' => $uid, ':id' => (int)$storyId]);
    json_response(['status' => 'ok']);
}

if ($action === 'delete') {
    $storyId = filter_var($payload['storyId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    $upd = $pdo->prepare(
        'UPDATE pro_stories SET moderation_state = "DELETED"
         WHERE id = :id AND pro_user_id = :u AND moderation_state = "VISIBLE"'
    );
    $upd->execute([':id' => (int)$storyId, ':u' => $uid]);
    // Same answer for missing and not-yours: ids of other users' stories stay private.
    if ($upd->rowCount() !== 1) {
        json_response(['status' => 'error', 'message' => 'Hikâye bulunamadı.'], 404);
    }
    log_security_audit('STORY_DELETED', 'STORY', (string)$storyId);
    json_response(['status' => 'ok']);
}

if ($action !== 'create') {
    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

// Only pros publish stories (customers watch).
if (!in_array($user['role'], ['MASTER', 'ADMIN'], true)) {
    json_response(['status' => 'error', 'message' => 'Hikâyeyi yalnızca ustalar paylaşabilir.'], 403);
}
enforce_waf_rate_limit('story_create', USTANOMI_STORY_PER_DAY, 86400);

if (empty($_FILES['media']) || !is_array($_FILES['media']) || is_array($_FILES['media']['name'] ?? null)) {
    json_response(['status' => 'error', 'message' => 'Lütfen bir fotoğraf veya video seçin.'], 400);
}
$caption    = normalize_story_caption((string)($payload['caption'] ?? ''));
$durationMs = filter_var($payload['durationMs'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 0]]);

// Decide image vs video from the bytes, never from the extension.
$fh     = fopen((string)$_FILES['media']['tmp_name'], 'rb');
$header = $fh !== false ? (string)fread($fh, 12) : '';
if ($fh !== false) {
    fclose($fh);
}
$isVideo = detect_video_container($header) !== null;

try {
    if ($isVideo) {
        if (is_int($durationMs) && $durationMs > USTANOMI_STORY_VIDEO_MAX_MS) {
            throw new RuntimeException('Hikâye videosu en fazla ' . (USTANOMI_STORY_VIDEO_MAX_MS / 1000) . ' saniye olabilir.');
        }
        $media     = validate_uploaded_video($_FILES['media']);
        $mediaType = 'VIDEO';
        $shownMs   = is_int($durationMs) && $durationMs > 0 ? $durationMs : USTANOMI_STORY_VIDEO_MAX_MS;
    } else {
        $media     = validate_uploaded_file_magic($_FILES['media'], false, USTANOMI_STORY_IMAGE_MAX_B);
        $mediaType = 'IMAGE';
        $shownMs   = USTANOMI_STORY_IMAGE_MS;
    }
} catch (RuntimeException $ex) {
    log_security_audit('STORY_UPLOAD_REJECTED', 'STORY', null, ['reason' => $ex->getMessage()]);
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}

$dir = dirname(__DIR__) . '/uploads/stories';
if (!is_dir($dir) && !mkdir($dir, 0750, true) && !is_dir($dir)) {
    json_response(['status' => 'error', 'message' => 'Depolama alanı hazırlanamadı.'], 500);
}
$dest = $dir . '/' . $media['stored_filename'];
if (!move_uploaded_file((string)$_FILES['media']['tmp_name'], $dest)) {
    json_response(['status' => 'error', 'message' => 'Dosya kaydedilemedi.'], 500);
}
@chmod($dest, 0640);

try {
    $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
    $pdo->prepare(
        'INSERT INTO pro_stories (pro_user_id, media_type, media_filename, media_mime, media_size_bytes,
                                  duration_ms, caption, created_at, expires_at)
         VALUES (:u, :type, :file, :mime, :size, :dur, :cap, :created, :expires)'
    )->execute([
        ':u'       => $uid,
        ':type'    => $mediaType,
        ':file'    => $media['stored_filename'],
        ':mime'    => $media['mime'],
        ':size'    => $media['size'],
        ':dur'     => $shownMs,
        ':cap'     => $caption,
        ':created' => $now->format('Y-m-d H:i:s'),
        ':expires' => story_expires_at($now),
    ]);
} catch (Throwable $ex) {
    @unlink($dest);
    log_security_audit('STORY_DB_FAILED', 'STORY', null, ['reason' => $ex->getMessage()]);
    json_response(['status' => 'error', 'message' => 'Hikâye kaydedilemedi, lütfen tekrar deneyin.'], 500);
}
$id = (int)$pdo->lastInsertId();
log_security_audit('STORY_SHARED', 'STORY', (string)$id, ['type' => $mediaType]);

json_response([
    'status' => 'ok',
    'story'  => [
        'id'         => $id,
        'mediaType'  => $mediaType,
        'mediaUrl'   => story_media_url($media['stored_filename']),
        'durationMs' => $shownMs,
        'caption'    => e($caption),
        'createdAt'  => $now->format('Y-m-d H:i:s'),
        'expiresAt'  => story_expires_at($now),
        'seen'       => true,
    ],
], 201);
