<?php
declare(strict_types=1);

// K8: deleted content's files leave their public URL. php tests/php/media_quarantine_test.php

require_once __DIR__ . '/../../includes/media-quarantine.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}

$root = sys_get_temp_dir() . '/ust_q_' . bin2hex(random_bytes(4));
mkdir("$root/videos", 0777, true);
$f = str_repeat('a', 32) . '.mp4';
file_put_contents("$root/videos/$f", 'x');
touch("$root/videos/$f", time() - (60 * 86400));
check('moved one file', quarantine_uploads(["videos/$f", '../etc/passwd', 'videos/evil.php', "videos/$f"], $root) === 1);
check('gone from the public folder', !is_file("$root/videos/$f"));
check('kept under _removed', is_file("$root/_removed/videos/$f"));
check('SD-5 quarantine stamps fresh mtime on move', (int)filemtime("$root/_removed/videos/$f") >= time() - 5);
check('path traversal ignored', quarantine_uploads(['../../x/' . str_repeat('b', 32) . '.jpg'], $root) === 0);

$dir = str_repeat('b', 32);
mkdir("$root/hls/$dir", 0750, true);
file_put_contents("$root/hls/$dir/master.m3u8", 'test');
file_put_contents("$root/hls/$dir/480p_000.ts", 'test');
check('only a complete HLS directory can move', quarantine_uploads(["hls/$dir/480p_000.ts", "hls/$dir/..", 'hls/..', "hls/$dir\n"], $root) === 0);
check('HLS directory moved once', quarantine_uploads(["hls/$dir", "hls/$dir"], $root) === 1
    && !is_dir("$root/hls/$dir") && is_file("$root/_removed/hls/$dir/480p_000.ts"));
$api = (string)file_get_contents(__DIR__ . '/../../api/social.php');
check('post delete quarantines its files', str_contains($api, 'quarantine_uploads(post_media_paths($pdo, (int)$postId))'));
$st = (string)file_get_contents(__DIR__ . '/../../api/stories.php');
check('story delete quarantines its file', str_contains($st, 'quarantine_uploads(array_filter([story_media_path($pdo, (int)$storyId)]))'));

exit($failures === 0 ? 0 : 1);
