<?php
declare(strict_types=1);

// Run: php tests/php/video_delivery_test.php   (exit code 1 on failure)
// Server-side measurement (ffprobe) and delivery (H.264/AAC MP4, faststart)
// of uploaded videos. Pure parts only: no ffmpeg on the test machine.

require_once __DIR__ . '/../../includes/video-upload.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- ffprobe output ---
$iphone = json_encode([
    'streams' => [
        ['codec_type' => 'video', 'codec_name' => 'hevc', 'width' => 1920, 'height' => 1080],
        ['codec_type' => 'audio', 'codec_name' => 'aac'],
    ],
    'format' => ['format_name' => 'mov,mp4,m4a,3gp,3g2,mj2', 'duration' => '12.345'],
]);
$p = parse_ffprobe_output($iphone);
check('duration in ms from the container', $p !== null && $p['duration_ms'] === 12345);
check('codecs and size read', $p['vcodec'] === 'hevc' && $p['acodec'] === 'aac' && $p['width'] === 1920);
check('iPhone HEVC needs a transcode', video_delivery_plan($p) === 'transcode');

$android = json_encode([
    'streams' => [['codec_type' => 'video', 'codec_name' => 'h264', 'duration' => '7.0'], ['codec_type' => 'audio', 'codec_name' => 'aac']],
    'format' => ['format_name' => 'mov,mp4,m4a,3gp,3g2,mj2', 'duration' => '7.0'],
]);
check('H.264/AAC MP4 is only remuxed (faststart)', video_delivery_plan(parse_ffprobe_output($android)) === 'remux');
$silent = json_encode(['streams' => [['codec_type' => 'video', 'codec_name' => 'h264']], 'format' => ['format_name' => 'mov,mp4,m4a,3gp,3g2,mj2', 'duration' => '3']]);
check('no audio track is fine for a remux', video_delivery_plan(parse_ffprobe_output($silent)) === 'remux');
$webm = json_encode(['streams' => [['codec_type' => 'video', 'codec_name' => 'vp9']], 'format' => ['format_name' => 'matroska,webm', 'duration' => '3']]);
check('other containers are transcoded', video_delivery_plan(parse_ffprobe_output($webm)) === 'transcode');
check('audio only: not a video', parse_ffprobe_output(json_encode(['streams' => [['codec_type' => 'audio', 'codec_name' => 'aac']], 'format' => ['duration' => '3']])) === null);
check('garbage: null', parse_ffprobe_output('not json') === null && parse_ffprobe_output('{"streams":[]}') === null);
check('zero duration: null', parse_ffprobe_output(json_encode(['streams' => [['codec_type' => 'video', 'codec_name' => 'h264']], 'format' => ['duration' => '0']])) === null);

// --- commands ---
$t = ffmpeg_delivery_command('/usr/bin/ffmpeg', "/up/a b'.mov", '/up/a.deliver.mp4', 'transcode');
check('transcode: H.264 high 4.1, yuv420p, AAC, faststart', str_contains($t, '-c:v libx264') && str_contains($t, '-profile:v high -level 4.1')
    && str_contains($t, 'yuv420p') && str_contains($t, '-c:a aac') && str_contains($t, '-movflags +faststart'));
check('transcode: capped at 1080 px tall, even sizes', str_contains($t, escapeshellarg("scale='min(1080,iw)':-2")));
check('paths escaped', str_contains($t, escapeshellarg("/up/a b'.mov")) && str_ends_with($t, escapeshellarg('/up/a.deliver.mp4')));
$r = ffmpeg_delivery_command('/usr/bin/ffmpeg', '/up/a.mp4', '/up/a.deliver.mp4', 'remux');
check('remux: stream copy + faststart, no encoder', str_contains($r, ' -c copy') && str_contains($r, '-movflags +faststart') && !str_contains($r, 'libx264'));
check('ffprobe asks for json format + streams', str_contains(ffprobe_command('/p', '/v.mp4'), '-print_format json -show_format -show_streams'));
check('timeout wraps the command and kills after a grace period', with_timeout('cmd', 120, true) === 'timeout -k 5 120 cmd');
check('timeout at least 10 s', with_timeout('cmd', 1, true) === 'timeout -k 5 10 cmd');
check('no timeout tool: command as is', with_timeout('cmd', 120, false) === 'cmd');
check('ffmpeg time limit is 3 minutes', USTANOMI_FFMPEG_TIMEOUT_S === 180);

// --- endpoint wiring (read the source) ---
$src = (string)file_get_contents(__DIR__ . '/../../api/talent_video_upload.php');
check('showcase: server measures the duration', str_contains($src, 'trusted_video_duration($destPath'));
check('showcase: measured after the trim, before the DB row', strpos($src, 'trusted_video_duration(') > strpos($src, 'trim_video_file(') && strpos($src, 'trusted_video_duration(') < strpos($src, 'INSERT INTO talent_posts'));
check('showcase: too long → file removed, 400', str_contains($src, "@unlink(\$destPath);\n    log_security_audit('VIDEO_UPLOAD_REJECTED'") || str_contains($src, "@unlink(\$destPath);\r\n    log_security_audit('VIDEO_UPLOAD_REJECTED'"));
check('showcase: delivered file name/mime/size are what is stored', str_contains($src, "\$video['stored_filename'] = \$delivered['stored_filename'];") && str_contains($src, "\$video['mime']            = \$delivered['mime'];"));
$st = (string)file_get_contents(__DIR__ . '/../../api/stories.php');
check('stories: video measured and delivered too', str_contains($st, 'trusted_video_duration($dest') && str_contains($st, 'make_video_streamable($dest'));
check('stories: shown duration is the measured one', str_contains($st, "\$shownMs   = \$measured['duration_ms'];"));
check('deploy guide names ffprobe and timeout', str_contains((string)file_get_contents(__DIR__ . '/../../docs/DEPLOY_CYBERPANEL.md'), 'ffprobe'));

exit($failures === 0 ? 0 : 1);
