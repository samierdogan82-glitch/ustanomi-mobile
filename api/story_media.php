<?php
declare(strict_types=1);

// Guests can view active public stories. Only the author can access the
// archive. Highlights retain the same audience and moderation checks.

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/stories.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/media-stream.php';

init_secure_session();
$viewer = (int)($_SESSION['user_id'] ?? 0);
$id     = filter_var($_GET['id'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);

function story_media_not_found(): never
{
    http_response_code(404);
    header('Cache-Control: no-store');
    exit;
}

if ($id === false || $id === null) {
    story_media_not_found();
}
$pdo = db();
$q = $pdo->prepare('SELECT s.audience, s.author_user_id, s.media_filename, s.media_mime FROM pro_stories s
     JOIN users u ON u.id = s.author_user_id AND u.is_suspended=0
     WHERE s.id = :id AND s.moderation_state = "VISIBLE"
       AND (s.expires_at > UTC_TIMESTAMP() OR s.author_user_id = :own OR EXISTS (
            SELECT 1 FROM story_highlight_items hi
            JOIN story_highlights h ON h.id = hi.highlight_id AND h.owner_user_id = s.author_user_id
            WHERE hi.story_id = s.id))
       AND ' . story_access_sql('s', ':acc_owner', ':acc_member'));
$q->execute([':id' => $id, ':own' => $viewer, ':acc_owner' => $viewer, ':acc_member' => $viewer]);
$row = $q->fetch();
if (!$row || ($viewer <= 0 && $row['audience'] !== 'PUBLIC') || is_blocked_between($pdo, $viewer, (int)$row['author_user_id'])) {
    story_media_not_found();
}
$file = (string)$row['media_filename'];
if (preg_match('/^[a-f0-9]{32}\.(jpg|png|webp|mp4|mov|3gp)$/', $file) !== 1) {
    story_media_not_found();
}
// Shared streamer: releases the session lock, single Range, private cache.
$folder = $row['audience'] === 'CLOSE_FRIENDS' ? USTANOMI_STORY_PRIVATE_DIR : 'stories';
media_stream_file(dirname(__DIR__) . '/uploads/' . $folder . '/' . $file, (string)$row['media_mime']);
