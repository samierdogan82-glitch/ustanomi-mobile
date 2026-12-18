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

    // M-2: apply_exif_orientation rotates pixels before metadata strip.
    $rect = imagecreatetruecolor(20, 10);
    $black = imagecolorallocate($rect, 0, 0, 0);
    $red = imagecolorallocate($rect, 255, 0, 0);
    imagefill($rect, 0, 0, $black);
    imagesetpixel($rect, 0, 0, $red);
    $rot = apply_exif_orientation($rect, 6);
    $topRight = imagecolorat($rot, 9, 0);
    check('M-2 orientation 6 rotates 20x10 -> 10x20', imagesx($rot) === 10 && imagesy($rot) === 20
        && (($topRight >> 16) & 0xFF) > 200);

    // Full JPEG upload with EXIF Orientation=6 (tag 0x0112) when exif_read_data is present.
    imagejpeg($rect, $tmp, 95);
    $orientExif = "Exif\0\0II"
        . pack('vV', 42, 8)
        . pack('v', 1)
        . pack('vvVV', 0x0112, 3, 1, 6)
        . pack('V', 0);
    $rawJpg = (string)file_get_contents($tmp);
    file_put_contents($tmp, substr($rawJpg, 0, 2) . "\xff\xe1" . pack('n', strlen($orientExif) + 2) . $orientExif . substr($rawJpg, 2));
    if (function_exists('exif_read_data')) {
        sanitize_upload_image($tmp, ['mime' => 'image/jpeg'], 100000);
        $info = getimagesize($tmp);
        check('M-2 sanitize_upload_image rotates JPEG before stripping EXIF', $info !== false
            && $info[0] === 10 && $info[1] === 20
            && !str_contains((string)file_get_contents($tmp), 'Exif'));
    }
} finally {
    unlink($tmp);
}

// M-4 + R-7: O9 — no app-role ADMIN ownership bypass on checkout, lead cancel, document upload, escrow_jobs, or reviews.
foreach ([
    'api/checkout.php'        => "owner_customer_id",
    'api/leads.php'           => "action === 'cancel'",
    'api/upload_document.php' => 'LEAD_PHOTO',
    'api/escrow_jobs.php'     => 'dispute_job_for',
    'api/reviews.php'         => 'canReview',
] as $rel => $needle) {
    $src = (string)file_get_contents(__DIR__ . '/../../' . $rel);
    check("O9 no ADMIN role bypass in $rel", !preg_match("/\\\$user\\['role'\\]\\s*(?:===|!==)\\s*'ADMIN'/", $src));
}
