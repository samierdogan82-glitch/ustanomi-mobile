<?php
declare(strict_types=1);

// Run: php tests/php/video_hls_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/video-hls.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}
$_SERVER['HTTP_HOST'] = 'example.test';
$dir = str_repeat('ab', 16);

// --- flag, columns, urls ---
putenv('USTANOMI_HLS');
check('off by default', hls_enabled() === false);
check('off: no extra columns, no url even for a ready row', hls_columns_sql('p.') === ''
    && hls_url_for_row(['hls_state' => 'READY', 'hls_dir' => $dir]) === null);
putenv('USTANOMI_HLS=1');
check('on with =1', hls_enabled() === true);
check('on: columns are selected with the prefix', hls_columns_sql('p.') === ', p.hls_state, p.hls_dir' && hls_columns_sql() === ', hls_state, hls_dir');
check('a bad prefix selects nothing', hls_columns_sql('p; DROP') === '');
check('ready row gets the master playlist url', hls_url_for_row(['hls_state' => 'READY', 'hls_dir' => $dir]) === "http://example.test/uploads/hls/$dir/master.m3u8");
check('pending, failed and unqueued rows get none', hls_url_for_row(['hls_state' => 'PENDING', 'hls_dir' => $dir]) === null
    && hls_url_for_row(['hls_state' => 'FAILED', 'hls_dir' => null]) === null && hls_url_for_row([]) === null);
check('an unexpected folder name never reaches a url', showcase_hls_url('../etc') === null && showcase_hls_url('') === null
    && showcase_hls_url(null) === null && hls_url_for_row(['hls_state' => 'READY', 'hls_dir' => '../../x']) === null);
check('new folder names are 32 hex and differ', hls_valid_dir(hls_new_dir_name()) && hls_new_dir_name() !== hls_new_dir_name());
putenv('USTANOMI_HLS');

// --- renditions ---
$r1080 = hls_renditions_for(1080, 1920);
check('a 1080x1920 portrait source gets 720p and 480p', array_column($r1080, 'name') === ['720p', '480p']);
check('widths keep the aspect ratio and are even', $r1080[0]['width'] === 406 && $r1080[1]['width'] === 270 && $r1080[0]['height'] === 720);
check('landscape works too', hls_renditions_for(1920, 1080)[0]['width'] === 1280);
check('a 480p source is never upscaled to 720p', array_column(hls_renditions_for(854, 480), 'name') === ['480p']);
$small = hls_renditions_for(320, 240);
check('a tiny source gets one stream at its own size', count($small) === 1 && $small[0]['height'] === 240 && $small[0]['width'] === 320);
check('odd sizes are rounded to even', hls_renditions_for(321, 241)[0]['height'] % 2 === 0 && hls_renditions_for(321, 241)[0]['width'] % 2 === 0);
check('an unmeasured source gets nothing', hls_renditions_for(0, 0) === [] && hls_renditions_for(-1, 720) === []);

// --- command ---
$cmd = ffmpeg_hls_command('/usr/bin/ffmpeg', '/v/in put.mp4', '/out/dir', $r1080[0]);
check('scales to the rendition height', str_contains($cmd, 'scale=-2:720'));
check('H.264 main + AAC stereo', str_contains($cmd, '-c:v libx264') && str_contains($cmd, '-profile:v main') && str_contains($cmd, '-c:a aac') && str_contains($cmd, '-ac 2'));
check('bitrate, peak and buffer follow the rendition', str_contains($cmd, '-b:v 2500k') && str_contains($cmd, '-maxrate 3000k') && str_contains($cmd, '-bufsize 5000k') && str_contains($cmd, '-b:a 128k'));
check('a keyframe at every segment start', str_contains($cmd, '-sc_threshold 0') && str_contains($cmd, 'n_forced*' . HLS_SEGMENT_SECONDS));
check('VOD playlist with 4 s segments', str_contains($cmd, '-hls_time 4') && str_contains($cmd, '-hls_playlist_type vod'));
// PHP on Windows turns % into a space inside escapeshellarg(); the server is Linux.
check('segment and playlist paths carry the rendition name', preg_match('#/out/dir/720p_.03d[.]ts#', $cmd) === 1 && str_contains($cmd, '720p.m3u8'));
check('paths are shell-quoted', str_contains($cmd, escapeshellarg('/v/in put.mp4')));
check('audio is optional (silent clips still convert)', str_contains($cmd, '-map 0:a:0?'));
check('a hostile rendition name cannot leave the folder', !str_contains(ffmpeg_hls_command('ffmpeg', 'in', '/out', ['name' => '../x; rm', 'height' => 480, 'video_kbps' => 1, 'audio_kbps' => 1]), '..'));

// --- master playlist ---
$m = hls_master_playlist($r1080);
$lines = explode("\n", trim($m));
check('starts with the HLS header', $lines[0] === '#EXTM3U' && str_ends_with($m, "\n"));
check('lists both renditions, tallest first', $lines[4] === '720p.m3u8' && $lines[6] === '480p.m3u8');
check('resolution and bandwidth per rendition', str_contains($lines[3], 'RESOLUTION=406x720') && str_contains($lines[3], 'BANDWIDTH=3128000')
    && str_contains($lines[5], 'RESOLUTION=270x480') && str_contains($lines[5], 'BANDWIDTH=1296000'));
check('declares the codecs', str_contains($lines[3], 'CODECS="avc1.4d401f,mp4a.40.2"'));
check('one rendition gives a valid one-stream playlist', substr_count(hls_master_playlist($small), '#EXT-X-STREAM-INF') === 1);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
