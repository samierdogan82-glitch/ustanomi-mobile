<?php
declare(strict_types=1);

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

    $image = @imagecreatefromstring((string)file_get_contents($tmp));
    if (!$image) {
        throw new RuntimeException('Görsel okunamadı.');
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
