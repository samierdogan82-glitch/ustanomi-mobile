<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/safe-image.php';
require_once __DIR__ . '/../../includes/video-hls.php';

function check(string $name, bool $ok): void
{
    if (!$ok) {
        throw new RuntimeException("FAIL $name");
    }
    echo "PASS $name\n";
}

if (PHP_SAPI !== 'cli') {
    exit(2);
}
$rules = file_get_contents(__DIR__ . '/../../.htaccess');
check('no direct story file access', str_contains($rules, 'RewriteRule ^uploads/stories(/|$) - [F,L,NC]'));
check('post media goes through visibility gate', str_contains($rules,
    'RewriteRule ^uploads/(videos|posters|photos|hls)(/|$) api/post_media.php [L,NC]'));

foreach ([
    ffmpeg_poster_command('ffmpeg','in','out'),
    ffmpeg_trim_command('ffmpeg','in','out',0,1000),
    ffmpeg_delivery_command('ffmpeg','in','out','remux'),
    ffmpeg_delivery_command('ffmpeg','in','out','transcode'),
    ffmpeg_hls_command('ffmpeg','in','out',HLS_RENDITIONS[0]),
] as $cmd) {
    check('explicit stream mapping, no input tags or chapters', str_contains($cmd, '-map 0:v:0')
        && str_contains($cmd,'-map_metadata -1 -map_metadata:s -1 -map_chapters -1'));
}
putenv('USTANOMI_FFMPEG=' . __DIR__ . '/missing');
check('missing encoder has no delivery', make_video_streamable(__FILE__) === null);

$tmp = tempnam(sys_get_temp_dir(), 'n03');
try {
    file_put_contents($tmp, 'invalid');
    try {
        sanitize_upload_image($tmp, ['mime'=>'image/jpeg'], 1024);
        check('reject invalid bytes', false);
    } catch (RuntimeException $e) {
        check('invalid image rejected', !str_starts_with($e->getMessage(), 'FAIL'));
    }
    if (!extension_loaded('gd')) {
        echo "SKIP pixel checks require GD\n";
        return;
    }
    $image = imagecreatetruecolor(12, 16);
    foreach (['jpeg', 'png', 'webp'] as $format) {
        $encoder = 'image' . $format;
        if (!function_exists($encoder)) {
            continue;
        }
        $encoder($image, $tmp);
        if ($format === 'jpeg') {
            // Little endian EXIF GPS IFD with synthetic north latitude reference.
            $exif = "Exif\0\0II" . pack('vVvvvVVV', 42, 8, 1, 0x8825, 4, 1, 26, 0)
                . pack('vvvVVV', 1, 1, 2, 2, 78, 0);
            $raw = file_get_contents($tmp);
            file_put_contents($tmp, substr($raw,0,2) . "\xff\xe1" . pack('n',strlen($exif)+2) . $exif . substr($raw,2));
            if (function_exists('exif_read_data')) {
                check('input contains GPS', (exif_read_data($tmp)['GPSLatitudeRef'] ?? '') === 'N');
            }
        }
        file_put_contents($tmp, 'N03_private_tag', FILE_APPEND);
        $result = sanitize_upload_image($tmp, ['mime'=>'image/' . $format], 100000);
        $clean = file_get_contents($tmp);
        check("$format pixels only", !str_contains($clean,'Exif') && !str_contains($clean,'N03_private_tag')
            && getimagesize($tmp)['mime'] === $result['mime'] && strlen($clean) === $result['size']
            && hash('sha256',$clean) === $result['sha256']);
    }
} finally {
    unlink($tmp);
}
