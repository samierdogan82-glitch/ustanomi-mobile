<?php
declare(strict_types=1);

/** Applies EXIF orientation (1..8) before pixel re-encoding strips metadata. */
function apply_exif_orientation(\GdImage $image, int $orientation): \GdImage
{
    return match ($orientation) {
        2 => (function (\GdImage $im): \GdImage {
            imageflip($im, IMG_FLIP_HORIZONTAL);
            return $im;
        })($image),
        3 => imagerotate($image, 180, 0) ?: $image,
        4 => (function (\GdImage $im): \GdImage {
            imageflip($im, IMG_FLIP_VERTICAL);
            return $im;
        })($image),
        5 => (function (\GdImage $im): \GdImage {
            imageflip($im, IMG_FLIP_HORIZONTAL);
            return imagerotate($im, 90, 0) ?: $im;
        })($image),
        6 => imagerotate($image, 270, 0) ?: $image,
        7 => (function (\GdImage $im): \GdImage {
            imageflip($im, IMG_FLIP_HORIZONTAL);
            return imagerotate($im, 270, 0) ?: $im;
        })($image),
        8 => imagerotate($image, 90, 0) ?: $image,
        default => $image,
    };
}

/** Replace PHP's verified temporary upload with pixels only, before moving it. */
function sanitize_upload_image(string $tmp, array $media, int $maxBytes): array
{
    $info = @getimagesize($tmp);
    $mime = $media['mime'];
    $encoder = match ($mime) {
        'image/jpeg' => 'imagejpeg',
        'image/png' => 'imagepng',
        'image/webp' => 'imagewebp',
        default => null,
    };
    if (!$info || $info['mime'] !== $mime || min($info[0], $info[1]) < 1
        || $info[0] * $info[1] > 16000000 || !$encoder
        || !function_exists('imagecreatefromstring') || !function_exists($encoder)) {
        throw new RuntimeException('Görsel güvenli biçimde işlenemedi.');
    }

    $orientation = 1;
    if ($mime === 'image/jpeg' && function_exists('exif_read_data')) {
        $exif = @exif_read_data($tmp);
        if (is_array($exif)) {
            $orientation = (int)($exif['Orientation'] ?? 1);
        }
    }

    $image = @imagecreatefromstring((string)file_get_contents($tmp));
    if (!$image) {
        throw new RuntimeException('Görsel okunamadı.');
    }
    if ($mime === 'image/jpeg' && $orientation >= 2 && $orientation <= 8) {
        $image = apply_exif_orientation($image, $orientation);
    }
    imagesavealpha($image, true);
    // Truncate first. A codec may report success without emitting bytes.
    $output = @fopen($tmp, 'wb');
    if (!$output) {
        throw new RuntimeException('Görsel yazılamadı.');
    }
    try {
        $ok = @$encoder($image, $output, $mime === 'image/png' ? 6 : 90);
    } finally {
        if (is_resource($output)) {
            fclose($output);
        }
    }
    clearstatcache(true, $tmp);
    $size = (int)filesize($tmp);
    if (!$ok || $size <= 0 || $size > $maxBytes
        || (@getimagesize($tmp)['mime'] ?? null) !== $mime || !($hash = hash_file('sha256', $tmp))) {
        throw new RuntimeException('Görsel kaydedilemedi veya boyut sınırını aştı.');
    }
    return ['size' => $size, 'sha256' => $hash] + $media;
}
