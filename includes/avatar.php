<?php
declare(strict_types=1);

/**
 * Profile photos are public, so the uploaded file is never stored as is: it
 * is decoded and written out as a new JPEG (at most 512x512), which drops
 * EXIF data such as GPS position and camera serial. Needs the GD extension;
 * api/avatar_upload.php refuses (503) without it.
 */

const AVATAR_MAX_SIDE = 512;
const AVATAR_DIR = 'avatars';

/** Re-encoded JPEG bytes, or null when the bytes are not a decodable image (or GD is missing). */
function avatar_reencode(string $bytes, int $maxSide = AVATAR_MAX_SIDE): ?string
{
    if ($bytes === '' || !function_exists('imagecreatefromstring')) {
        return null;
    }
    $src = @imagecreatefromstring($bytes);
    if ($src === false) {
        return null;
    }
    $w = imagesx($src);
    $h = imagesy($src);
    $scale = min(1.0, $maxSide / max($w, $h));
    $nw = max(1, (int)round($w * $scale));
    $nh = max(1, (int)round($h * $scale));
    $dst = imagecreatetruecolor($nw, $nh);
    // PNG/WebP transparency becomes white rather than black.
    imagefilledrectangle($dst, 0, 0, $nw - 1, $nh - 1, imagecolorallocate($dst, 255, 255, 255));
    imagecopyresampled($dst, $src, 0, 0, 0, 0, $nw, $nh, $w, $h);
    ob_start();
    imagejpeg($dst, null, 85);
    return (string)ob_get_clean();
}

/** Unguessable stored name (the uploads folder is web-served). */
function avatar_new_filename(): string
{
    return bin2hex(random_bytes(16)) . '.jpg';
}

/** Public URL for a stored avatar file name, or null when there is none. */
function avatar_public_url(?string $file): ?string
{
    if ($file === null || preg_match('/^[a-f0-9]{32}\.jpg$/', $file) !== 1) {
        return null;
    }
    require_once __DIR__ . '/video-upload.php';
    return uploads_public_base() . '/uploads/' . AVATAR_DIR . '/' . $file;
}
