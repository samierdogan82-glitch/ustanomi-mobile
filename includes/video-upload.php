<?php
declare(strict_types=1);

/**
 * Showcase video validation and storage helpers.
 *
 * Trust nothing the client says about the file: the container is detected from
 * the ISO-BMFF `ftyp` box in the first bytes and must agree with finfo's MIME.
 */

const USTANOMI_VIDEO_MAX_BYTES       = 104_857_600; // 100 MB
const USTANOMI_VIDEO_MAX_DURATION_MS = 60_000;      // 60 s

/**
 * ISO-BMFF brands we accept, by container.
 * MP4 (Android, most encoders), QuickTime (iPhone camera), 3GPP (older Android).
 */
const USTANOMI_VIDEO_BRANDS = [
    'video/mp4'       => ['isom', 'iso2', 'iso4', 'iso5', 'iso6', 'mp41', 'mp42', 'avc1', 'dash', 'M4V ', 'MSNV', 'mmp4'],
    'video/quicktime' => ['qt  '],
    'video/3gpp'      => ['3gp4', '3gp5', '3gp6', '3gp7', '3ge6', '3gg6'],
];

const USTANOMI_VIDEO_EXT = [
    'video/mp4'       => 'mp4',
    'video/quicktime' => 'mov',
    'video/3gpp'      => '3gp',
];

/**
 * Detects the container from the first 12 bytes (size[4] 'ftyp' brand[4]).
 * Returns ['mime' => ..., 'ext' => ...] or null when it is not an accepted video.
 */
function detect_video_container(string $header): ?array
{
    if (strlen($header) < 12 || substr($header, 4, 4) !== 'ftyp') {
        return null;
    }
    $boxSize = unpack('N', substr($header, 0, 4))[1];
    if ($boxSize < 16) { // ftyp box = size + type + major brand + minor version (+ compat brands)
        return null;
    }
    $brand = substr($header, 8, 4);
    foreach (USTANOMI_VIDEO_BRANDS as $mime => $brands) {
        if (in_array($brand, $brands, true)) {
            return ['mime' => $mime, 'ext' => USTANOMI_VIDEO_EXT[$mime]];
        }
    }
    return null;
}

/** finfo reports some MP4 variants with these aliases. */
function normalize_video_mime(string $mime): string
{
    return match ($mime) {
        'video/x-m4v', 'application/mp4' => 'video/mp4',
        'video/3gpp2'                    => 'video/3gpp',
        default                          => $mime,
    };
}

/** Human-readable message for PHP upload errors (size limits come from php.ini). */
function upload_error_message(int $code): string
{
    return match ($code) {
        UPLOAD_ERR_INI_SIZE, UPLOAD_ERR_FORM_SIZE => 'Video en fazla 100 MB olabilir.',
        UPLOAD_ERR_PARTIAL                        => 'Yükleme yarıda kesildi, lütfen tekrar deneyin.',
        UPLOAD_ERR_NO_FILE                        => 'Lütfen bir video seçin.',
        default                                   => 'Video yüklenirken sunucu hatası oluştu.',
    };
}

/**
 * Validates an entry of $_FILES as a showcase video.
 *
 * @return array{mime: string, ext: string, size: int, sha256: string, stored_filename: string}
 * @throws RuntimeException with a user-facing Turkish message
 */
function validate_uploaded_video(array $file, int $maxBytes = USTANOMI_VIDEO_MAX_BYTES): array
{
    $error = (int)($file['error'] ?? UPLOAD_ERR_NO_FILE);
    if ($error !== UPLOAD_ERR_OK) {
        throw new RuntimeException(upload_error_message($error));
    }
    $tmpName = (string)($file['tmp_name'] ?? '');
    if ($tmpName === '' || !is_uploaded_file($tmpName)) {
        throw new RuntimeException('Geçersiz dosya yükleme kaynağı.');
    }
    $size = (int)filesize($tmpName); // never trust $file['size']
    if ($size <= 0 || $size > $maxBytes) {
        throw new RuntimeException('Video en fazla 100 MB olabilir.');
    }

    $fh = fopen($tmpName, 'rb');
    if ($fh === false) {
        throw new RuntimeException('Video okunamadı.');
    }
    $header = (string)fread($fh, 12);
    fclose($fh);

    $detected = detect_video_container($header);
    if ($detected === null) {
        throw new RuntimeException('Desteklenmeyen video biçimi. MP4 veya MOV yükleyin.');
    }
    $finfoMime = normalize_video_mime((string)(new finfo(FILEINFO_MIME_TYPE))->file($tmpName));
    if ($finfoMime !== $detected['mime']) {
        throw new RuntimeException('Video içeriği dosya türüyle uyuşmuyor.');
    }

    return [
        'mime'            => $detected['mime'],
        'ext'             => $detected['ext'],
        'size'            => $size,
        'sha256'          => (string)hash_file('sha256', $tmpName),
        'stored_filename' => bin2hex(random_bytes(16)) . '.' . $detected['ext'],
    ];
}

/**
 * Absolute URL for a stored showcase video. PUBLIC_BASE_URL (e.g. the CDN or
 * production origin) wins; otherwise the current request's host is used.
 */
function showcase_video_url(?string $storedFilename): ?string
{
    if ($storedFilename === null || $storedFilename === '') {
        return null;
    }
    if (preg_match('/^[a-f0-9]{32}\.(mp4|mov|3gp)$/', $storedFilename) !== 1) {
        return null; // never echo unexpected values into URLs
    }
    return uploads_public_base() . '/uploads/videos/' . $storedFilename;
}

/** Origin that serves /uploads: PUBLIC_BASE_URL (CDN) or the current request's host. */
function uploads_public_base(): string
{
    $base = rtrim((string)(getenv('PUBLIC_BASE_URL') ?: ''), '/');
    if ($base !== '') {
        return $base;
    }
    $host   = preg_replace('/[^A-Za-z0-9.\-:]/', '', (string)($_SERVER['HTTP_HOST'] ?? 'localhost'));
    $scheme = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
        || (($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https') ? 'https' : 'http';
    return $scheme . '://' . $host;
}
