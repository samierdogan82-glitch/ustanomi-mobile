<?php
declare(strict_types=1);

// Rewritten /uploads paths only. Never resolve an arbitrary path from a query parameter.
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/media-stream.php';

$path = explode('?', $_SERVER['REQUEST_URI'] ?? '', 2)[0];
if (!in_array($_SERVER['REQUEST_METHOD'], ['GET', 'HEAD'], true)) {
    media_not_found();
}
if (preg_match('#^/uploads/hls/([a-f0-9]{32})/(?:master\.m3u8|\d{1,4}p(?:\.m3u8|_\d{3,6}\.ts))$#D', $path, $m)) {
    $key = $m[1];
    $where = "p.hls_dir = ? AND p.hls_state = 'READY'";
} elseif (preg_match('#^/uploads/(videos|posters|photos)/([a-f0-9]{32}\.(?:jpg|png|webp|mp4|mov|3gp))$#D', $path, $m)) {
    $key = $m[2];
    $where = match ($m[1]) {
        'videos' => 'p.video_filename = ?',
        'posters' => 'p.poster_filename = ?',
        'photos' => 'EXISTS (SELECT 1 FROM talent_post_photos f WHERE f.talent_post_id=p.id AND f.filename=?)',
    };
} else {
    media_not_found();
}

$file = dirname(__DIR__) . $path;
if (!is_file($file) || is_link($file) || is_link(dirname($file))) {
    media_not_found();
}
$q = db()->prepare("SELECT 1 FROM talent_posts p JOIN users u ON u.id=p.author_user_id
    WHERE p.moderation_state='VISIBLE' AND u.is_suspended=0 AND $where LIMIT 1");
$q->execute([$key]);
if (!$q->fetchColumn()) {
    media_not_found();
}
$mime = match (pathinfo($path, PATHINFO_EXTENSION)) {
    'm3u8' => 'application/vnd.apple.mpegurl', 'ts' => 'video/mp2t',
    'mp4' => 'video/mp4', 'mov' => 'video/quicktime', '3gp' => 'video/3gpp',
    'jpg' => 'image/jpeg', 'webp' => 'image/webp', 'png' => 'image/png',
};
media_stream_file($file, $mime);
