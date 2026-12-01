<?php
declare(strict_types=1);

/**
 * Close-friends story media, access-checked on every request:
 *   GET ?id=N   (session cookie)
 * The viewer must be the owner, or in the story's audience snapshot AND still
 * on the owner's close-friends list, with no block either way; the story must
 * be visible and either not expired, the viewer's own (archive), or kept in
 * one of the owner's highlights. Same 404 for every "no". Supports a single
 * byte Range (video players seek with it). Never cached by shared caches.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/stories.php';
require_once __DIR__ . '/../includes/social.php';

init_secure_session();
$viewer = (int)($_SESSION['user_id'] ?? 0);
$id     = filter_var($_GET['id'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);

function story_media_not_found(): never
{
    http_response_code(404);
    header('Cache-Control: no-store');
    exit;
}

if ($viewer <= 0 || $id === false || $id === null) {
    story_media_not_found();
}
$pdo = db();
$q = $pdo->prepare('SELECT s.pro_user_id, s.media_filename, s.media_mime FROM pro_stories s
     WHERE s.id = :id AND s.audience = "CLOSE_FRIENDS" AND s.moderation_state = "VISIBLE"
       AND (s.expires_at > UTC_TIMESTAMP() OR s.pro_user_id = :own OR EXISTS (
            SELECT 1 FROM story_highlight_items hi
            JOIN story_highlights h ON h.id = hi.highlight_id AND h.owner_user_id = s.pro_user_id
            WHERE hi.story_id = s.id))
       AND ' . story_access_sql('s', ':acc_owner', ':acc_member'));
$q->execute([':id' => $id, ':own' => $viewer, ':acc_owner' => $viewer, ':acc_member' => $viewer]);
$row = $q->fetch();
if (!$row || is_blocked_between($pdo, $viewer, (int)$row['pro_user_id'])) {
    story_media_not_found();
}
$file = (string)$row['media_filename'];
if (preg_match('/^[a-f0-9]{32}\.(jpg|png|webp|mp4|mov|3gp)$/', $file) !== 1) {
    story_media_not_found();
}
$path = dirname(__DIR__) . '/uploads/' . USTANOMI_STORY_PRIVATE_DIR . '/' . $file;
$size = is_file($path) ? (int)filesize($path) : 0;
if ($size <= 0) {
    story_media_not_found();
}

header('Content-Type: ' . (string)$row['media_mime']);
header('Cache-Control: private, no-store');
header('X-Content-Type-Options: nosniff');
header('Accept-Ranges: bytes');
$range = story_byte_range($_SERVER['HTTP_RANGE'] ?? null, $size);
if ($range === false) {
    http_response_code(416);
    header('Content-Range: bytes */' . $size);
    exit;
}
[$start, $end] = $range ?? [0, $size - 1];
if ($range !== null) {
    http_response_code(206);
    header("Content-Range: bytes $start-$end/$size");
}
header('Content-Length: ' . ($end - $start + 1));
$fh = fopen($path, 'rb');
if ($fh === false) {
    story_media_not_found();
}
fseek($fh, $start);
$left = $end - $start + 1;
while ($left > 0 && !feof($fh)) {
    $chunk = fread($fh, min(65536, $left));
    if ($chunk === false) {
        break;
    }
    echo $chunk;
    $left -= strlen($chunk);
}
fclose($fh);
