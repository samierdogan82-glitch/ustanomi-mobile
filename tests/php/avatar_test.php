<?php
declare(strict_types=1);

// Run: php tests/php/avatar_test.php   (needs the GD extension; skips without)
//
// avatar_reencode() turns an uploaded photo into a fresh JPEG at most
// 512x512: the original bytes — and any EXIF block (GPS, camera serial) — are
// not kept, because profile photos are public.

require_once __DIR__ . '/../../includes/avatar.php';

if (!function_exists('imagecreatefromstring')) {
    echo "SKIPPED: GD extension not loaded (run with -d extension=gd).\n";
    exit(0);
}

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

/** A JPEG of the given size with an APP1 "Exif" segment carrying a marker. */
function jpeg_with_exif(int $w, int $h, string $marker): string
{
    $img = imagecreatetruecolor($w, $h);
    imagefilledrectangle($img, 0, 0, $w - 1, $h - 1, imagecolorallocate($img, 200, 120, 40));
    ob_start();
    imagejpeg($img, null, 90);
    $jpeg = (string)ob_get_clean();
    $payload = "Exif\0\0" . $marker;
    $app1 = "\xFF\xE1" . pack('n', strlen($payload) + 2) . $payload;
    return substr($jpeg, 0, 2) . $app1 . substr($jpeg, 2);
}

$src = jpeg_with_exif(1600, 900, 'GPSTEST-41.0082N-28.9784E');
check('fixture really carries the EXIF marker', str_contains($src, 'GPSTEST'));

$out = avatar_reencode($src);
check('returns JPEG bytes', $out !== null && str_starts_with($out, "\xFF\xD8\xFF"));
check('EXIF / GPS marker removed', $out !== null && !str_contains($out, 'GPSTEST') && !str_contains($out, "Exif\0\0"));
$size = $out !== null ? getimagesizefromstring($out) : false;
check('longest side scaled to 512', $size !== false && $size[0] === 512 && $size[1] === 288);

$small = avatar_reencode(jpeg_with_exif(200, 300, 'X'));
$smallSize = $small !== null ? getimagesizefromstring($small) : false;
check('small photos are not upscaled', $smallSize !== false && $smallSize[0] === 200 && $smallSize[1] === 300);

check('not an image -> null', avatar_reencode("GIF89a not really an image") === null);
check('empty -> null', avatar_reencode('') === null);

check('stored name is random hex + .jpg', preg_match('/^[a-f0-9]{32}\.jpg$/', avatar_new_filename()) === 1);
check('two names differ', avatar_new_filename() !== avatar_new_filename());

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
