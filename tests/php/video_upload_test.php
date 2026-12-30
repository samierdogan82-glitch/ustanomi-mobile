<?php
declare(strict_types=1);

// Run: php tests/php/video_upload_test.php   (exit code 1 on failure)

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

/** size(4, big-endian) + 'ftyp' + major brand */
function ftyp(string $brand, int $size = 24): string
{
    return pack('N', $size) . 'ftyp' . $brand;
}

// Container detection from the ftyp box.
check('mp4 isom', detect_video_container(ftyp('isom')) === ['mime' => 'video/mp4', 'ext' => 'mp4']);
check('mp4 mp42', detect_video_container(ftyp('mp42'))['mime'] === 'video/mp4');
check('iPhone mov', detect_video_container(ftyp('qt  ')) === ['mime' => 'video/quicktime', 'ext' => 'mov']);
check('3gp', detect_video_container(ftyp('3gp5'))['ext'] === '3gp');
check('unknown brand rejected', detect_video_container(ftyp('heic')) === null);
check('jpeg rejected', detect_video_container("\xFF\xD8\xFF\xE0" . str_repeat("\0", 8)) === null);
check('php polyglot rejected', detect_video_container('<?php echo 1;') === null);
check('short header rejected', detect_video_container('ftyp') === null);
check('tiny ftyp box rejected', detect_video_container(ftyp('isom', 8)) === null);

// MIME aliases.
check('m4v alias', normalize_video_mime('video/x-m4v') === 'video/mp4');
check('mov unchanged', normalize_video_mime('video/quicktime') === 'video/quicktime');

// Upload errors become user-facing messages.
check('ini size message', str_contains(upload_error_message(UPLOAD_ERR_INI_SIZE), '100 MB'));

// validate_uploaded_video refuses files that did not come through an HTTP upload.
$tmp = tempnam(sys_get_temp_dir(), 'vid');
file_put_contents($tmp, ftyp('isom') . str_repeat("\0", 64));
try {
    validate_uploaded_video(['error' => UPLOAD_ERR_OK, 'tmp_name' => $tmp, 'size' => 88]);
    check('non-uploaded file rejected', false);
} catch (RuntimeException $e) {
    check('non-uploaded file rejected', str_contains($e->getMessage(), 'Geçersiz'));
}
unlink($tmp);

try {
    validate_uploaded_video(['error' => UPLOAD_ERR_INI_SIZE]);
    check('ini size error surfaces', false);
} catch (RuntimeException $e) {
    check('ini size error surfaces', str_contains($e->getMessage(), '100 MB'));
}

// URL builder only accepts names we generate.
putenv('PUBLIC_BASE_URL=https://cdn.example.com/');
$name = str_repeat('a', 32) . '.mp4';
check('url uses PUBLIC_BASE_URL', showcase_video_url($name) === 'https://cdn.example.com/uploads/videos/' . $name);
check('url rejects traversal', showcase_video_url('../../etc/passwd') === null);
check('url rejects php', showcase_video_url(str_repeat('a', 32) . '.php') === null);
check('url null passthrough', showcase_video_url(null) === null);

// Posters: image sniffing, URL validation and the ffmpeg command.
check('jpeg poster', detect_image_type("\xFF\xD8\xFF\xE1" . str_repeat("\0", 8)) === ['mime' => 'image/jpeg', 'ext' => 'jpg']);
check('png poster', detect_image_type("\x89PNG\r\n\x1A\n" . str_repeat("\0", 4))['ext'] === 'png');
check('webp poster', detect_image_type('RIFF' . "\0\0\0\0" . 'WEBP')['mime'] === 'image/webp');
check('gif rejected as poster', detect_image_type('GIF89a' . str_repeat("\0", 6)) === null);
check('mp4 rejected as poster', detect_image_type(ftyp('isom')) === null);
putenv('PUBLIC_BASE_URL=https://cdn.example');
check('poster url', showcase_poster_url(str_repeat('a', 32) . '.jpg') === 'https://cdn.example/uploads/posters/' . str_repeat('a', 32) . '.jpg');
check('poster url rejects traversal', showcase_poster_url('../x.jpg') === null && showcase_poster_url(null) === null);
putenv('PUBLIC_BASE_URL');
$cmd = ffmpeg_poster_command('/usr/bin/ffmpeg', '/srv/v/a b.mp4', '/srv/p/out.jpg', 500, 720);
check('ffmpeg: one frame at 0.5s', str_contains($cmd, '-ss 0.500') && str_contains($cmd, '-frames:v 1'));
check('ffmpeg: paths quoted', str_contains($cmd, escapeshellarg('/srv/v/a b.mp4')) && str_contains($cmd, escapeshellarg('/srv/p/out.jpg')));
check('ffmpeg: width clamped', str_contains(ffmpeg_poster_command('f', 'i', 'o', 0, 99999), 'scale=1920:-2'));
putenv('USTANOMI_FFMPEG=/definitely/not/here');
check('missing ffmpeg is null, not an error', ffmpeg_binary() === null);
check('no ffmpeg: generation is false', generate_video_poster(__FILE__, sys_get_temp_dir() . '/ustanomi_poster_test.jpg') === false);
putenv('USTANOMI_FFMPEG');

// M-5: probe_video isolates stderr from JSON stdout (no 2>&1).
$vuSrc = (string)file_get_contents(__DIR__ . '/../../includes/video-upload.php');
$probeFn = substr($vuSrc, (int)strpos($vuSrc, 'function probe_video('), 900);
check('M-5 probe_video never mixes stderr into JSON via 2>&1', !str_contains($probeFn, '2>&1'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
