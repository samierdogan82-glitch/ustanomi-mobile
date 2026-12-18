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

// ---------------------------------------------------------------------------
// Posters (cover images). Either uploaded by the app next to the video or
// extracted with ffmpeg on the server when it is installed.
// ---------------------------------------------------------------------------

const USTANOMI_POSTER_MAX_BYTES = 2_097_152; // 2 MB
const USTANOMI_POSTER_TYPES     = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp'];

/** Image type from the first 12 bytes; null when not JPEG/PNG/WebP. */
function detect_image_type(string $header): ?array
{
    if (strncmp($header, "\xFF\xD8\xFF", 3) === 0) {
        return ['mime' => 'image/jpeg', 'ext' => 'jpg'];
    }
    if (strncmp($header, "\x89PNG\r\n\x1A\n", 8) === 0) {
        return ['mime' => 'image/png', 'ext' => 'png'];
    }
    if (strlen($header) >= 12 && substr($header, 0, 4) === 'RIFF' && substr($header, 8, 4) === 'WEBP') {
        return ['mime' => 'image/webp', 'ext' => 'webp'];
    }
    return null;
}

/** Validates an optional poster upload the same way videos are validated. */
function validate_uploaded_poster(array $file, int $maxBytes = USTANOMI_POSTER_MAX_BYTES): array
{
    $error = (int)($file['error'] ?? UPLOAD_ERR_NO_FILE);
    if ($error !== UPLOAD_ERR_OK) {
        throw new RuntimeException(upload_error_message($error));
    }
    $tmpName = (string)($file['tmp_name'] ?? '');
    if ($tmpName === '' || !is_uploaded_file($tmpName)) {
        throw new RuntimeException('Geçersiz dosya yükleme kaynağı.');
    }
    $size = (int)filesize($tmpName);
    if ($size <= 0 || $size > $maxBytes) {
        throw new RuntimeException('Kapak görseli en fazla 2 MB olabilir.');
    }
    $fh = fopen($tmpName, 'rb');
    if ($fh === false) {
        throw new RuntimeException('Kapak görseli okunamadı.');
    }
    $header = (string)fread($fh, 12);
    fclose($fh);
    $detected = detect_image_type($header);
    if ($detected === null) {
        throw new RuntimeException('Kapak görseli JPEG, PNG veya WebP olmalıdır.');
    }
    $finfoMime = (string)(new finfo(FILEINFO_MIME_TYPE))->file($tmpName);
    if ($finfoMime !== $detected['mime']) {
        throw new RuntimeException('Kapak görseli dosya türüyle uyuşmuyor.');
    }
    $dims = @getimagesize($tmpName);
    if ($dims === false || (int)$dims[0] < 16 || (int)$dims[1] < 16 || (int)$dims[0] > 4096 || (int)$dims[1] > 4096) {
        throw new RuntimeException('Kapak görseli boyutu geçersiz.');
    }
    return [
        'mime'            => $detected['mime'],
        'ext'             => $detected['ext'],
        'size'            => $size,
        'stored_filename' => bin2hex(random_bytes(16)) . '.' . $detected['ext'],
    ];
}

/** Absolute URL for a stored poster; null for missing or unexpected names. */
function showcase_poster_url(?string $storedFilename): ?string
{
    if ($storedFilename === null || $storedFilename === '') {
        return null;
    }
    if (preg_match('/^[a-f0-9]{32}\.(jpg|png|webp)$/', $storedFilename) !== 1) {
        return null;
    }
    return uploads_public_base() . '/uploads/posters/' . $storedFilename;
}

/** ffmpeg binary: USTANOMI_FFMPEG from the env file, else the first on PATH; null when absent. */
function ffmpeg_binary(): ?string
{
    $env = trim((string)(getenv('USTANOMI_FFMPEG') ?: ''));
    if ($env !== '') {
        return is_file($env) && is_executable($env) ? $env : null;
    }
    if (!function_exists('exec') || DIRECTORY_SEPARATOR === '\\') {
        return null;
    }
    $out = [];
    @exec('command -v ffmpeg 2>/dev/null', $out);
    $bin = trim((string)($out[0] ?? ''));
    return $bin !== '' && is_executable($bin) ? $bin : null;
}

/** The exact command used for a poster: one frame at [$atMs], scaled to [$width]px wide. */
function ffmpeg_poster_command(string $bin, string $videoPath, string $posterPath, int $atMs = 500, int $width = 720): string
{
    $seconds = number_format(max(0, $atMs) / 1000, 3, '.', '');
    $width   = max(64, min(1920, $width));
    return escapeshellarg($bin)
        . ' -hide_banner -loglevel error -nostdin -y'
        . ' -ss ' . $seconds
        . ' -i ' . escapeshellarg($videoPath)
        . ' -map 0:v:0 -map_metadata -1 -map_metadata:s -1 -map_chapters -1 -frames:v 1 -an'
        . ' -vf ' . escapeshellarg('scale=' . $width . ':-2')
        . ' -q:v 4 ' . escapeshellarg($posterPath);
}

/** Extracts a JPEG poster; false when ffmpeg is unavailable or fails. Never throws. */
function generate_video_poster(string $videoPath, string $posterPath, int $atMs = 500): bool
{
    $bin = ffmpeg_binary();
    if ($bin === null || !is_file($videoPath)) {
        return false;
    }
    $out = [];
    $code = 1;
    @exec(with_timeout(ffmpeg_poster_command($bin, $videoPath, $posterPath, $atMs), 60) . ' 2>&1', $out, $code);
    if ($code !== 0 || !is_file($posterPath) || (int)filesize($posterPath) <= 0) {
        @unlink($posterPath);
        return false;
    }
    @chmod($posterPath, 0640);
    return true;
}

/** Shortest clip a trim may leave. */
const USTANOMI_VIDEO_MIN_CLIP_MS = 1000;

/**
 * Trim range sent with an upload (trimStartMs / trimEndMs). Null when no
 * trim was asked for; throws RuntimeException (Turkish message) when the
 * range is unusable. Both ends are needed; the clip is 1 s .. the max.
 * @return array{start:int,end:int}|null
 */
function parse_trim_range(mixed $start, mixed $end): ?array
{
    if (($start === null || $start === '') && ($end === null || $end === '')) {
        return null;
    }
    $s = filter_var($start, FILTER_VALIDATE_INT, ['options' => ['min_range' => 0]]);
    $e = filter_var($end, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    if ($s === false || $e === false || $e <= $s) {
        throw new RuntimeException('Geçersiz kırpma aralığı.');
    }
    $len = $e - $s;
    if ($len < USTANOMI_VIDEO_MIN_CLIP_MS) {
        throw new RuntimeException('Kırpılan video en az 1 saniye olmalıdır.');
    }
    if ($len > USTANOMI_VIDEO_MAX_DURATION_MS) {
        throw new RuntimeException('Video en fazla 60 saniye olabilir.');
    }
    return ['start' => $s, 'end' => $e];
}

/**
 * Cuts [$startMs, $endMs) out of $in into $out without re-encoding (fast; the
 * start snaps to the nearest earlier keyframe). faststart for streaming.
 */
function ffmpeg_trim_command(string $bin, string $in, string $out, int $startMs, int $endMs): string
{
    $sec = static fn(int $ms): string => number_format(max(0, $ms) / 1000, 3, '.', '');
    return escapeshellarg($bin)
        . ' -hide_banner -loglevel error -nostdin -y'
        . ' -ss ' . $sec($startMs)
        . ' -to ' . $sec($endMs)
        . ' -i ' . escapeshellarg($in)
        . ' -map 0:v:0 -map 0:a:0? -map_metadata -1 -map_metadata:s -1 -map_chapters -1'
        . ' -c copy -movflags +faststart -avoid_negative_ts make_zero '
        . escapeshellarg($out);
}

/**
 * Replaces the video at $path by its [$startMs, $endMs) clip. False when
 * ffmpeg is missing or fails (the original file is then left untouched).
 */
function trim_video_file(string $path, int $startMs, int $endMs): bool
{
    $bin = ffmpeg_binary();
    if ($bin === null || !function_exists('exec') || !is_file($path)) {
        return false;
    }
    $ext = pathinfo($path, PATHINFO_EXTENSION);
    $tmp = $path . '.trim.' . ($ext !== '' ? $ext : 'mp4');
    $out = [];
    $code = 1;
    @exec(with_timeout(ffmpeg_trim_command($bin, $path, $tmp, $startMs, $endMs)) . ' 2>&1', $out, $code);
    if ($code !== 0 || !is_file($tmp) || (int)filesize($tmp) <= 0 || !@rename($tmp, $path)) {
        @unlink($tmp);
        return false;
    }
    @chmod($path, 0640);
    return true;
}

// ---------------------------------------------------------------------------
// Delivery: every stored video is measured with ffprobe and made playable
// everywhere. iPhone HEVC/.mov and 3GP are re-encoded to H.264/AAC MP4; MP4
// that is already H.264 is only remuxed with faststart so playback starts
// before the whole file is down. Upload handlers discard the original if delivery fails.
// ---------------------------------------------------------------------------

/** Longest an ffmpeg/ffprobe run may take; a stuck process never holds a worker. */
const USTANOMI_FFMPEG_TIMEOUT_S = 180;

/** Codecs that play on Android, iOS and the web without re-encoding. */
const USTANOMI_VIDEO_OK_VCODECS = ['h264'];
const USTANOMI_VIDEO_OK_ACODECS = ['aac', 'mp3', ''];

/** ffprobe: USTANOMI_FFPROBE, else next to ffmpeg, else the first on PATH. */
function ffprobe_binary(): ?string
{
    $env = trim((string)(getenv('USTANOMI_FFPROBE') ?: ''));
    if ($env !== '') {
        return is_file($env) && is_executable($env) ? $env : null;
    }
    $ffmpeg = ffmpeg_binary();
    if ($ffmpeg !== null) {
        $sibling = dirname($ffmpeg) . '/ffprobe';
        if (is_file($sibling) && is_executable($sibling)) {
            return $sibling;
        }
    }
    if (!function_exists('exec') || DIRECTORY_SEPARATOR === '\\') {
        return null;
    }
    $out = [];
    @exec('command -v ffprobe 2>/dev/null', $out);
    $bin = trim((string)($out[0] ?? ''));
    return $bin !== '' && is_executable($bin) ? $bin : null;
}

/** Wraps a shell command in coreutils `timeout` (kills after $seconds); as is when the tool is missing. */
function with_timeout(string $cmd, int $seconds = USTANOMI_FFMPEG_TIMEOUT_S, ?bool $hasTimeout = null): string
{
    static $detected = null;
    if ($hasTimeout === null) {
        if ($detected === null) {
            $detected = false;
            if (function_exists('exec') && DIRECTORY_SEPARATOR !== '\\') {
                $out = [];
                @exec('command -v timeout 2>/dev/null', $out);
                $detected = trim((string)($out[0] ?? '')) !== '';
            }
        }
        $hasTimeout = $detected;
    }
    return $hasTimeout ? 'timeout -k 5 ' . max(10, $seconds) . ' ' . $cmd : $cmd;
}

/** JSON probe of the container and the first video / audio stream. */
function ffprobe_command(string $bin, string $path): string
{
    return escapeshellarg($bin)
        . ' -v error -print_format json -show_format -show_streams '
        . escapeshellarg($path);
}

/**
 * Reads what ffprobe printed. Pure, so it is tested without ffmpeg.
 * @return array{duration_ms:int, vcodec:string, acodec:string, width:int, height:int, format:string}|null
 */
function parse_ffprobe_output(string $json): ?array
{
    $d = json_decode($json, true);
    if (!is_array($d) || !is_array($d['streams'] ?? null)) {
        return null;
    }
    $video = null;
    $audio = null;
    foreach ($d['streams'] as $st) {
        if (!is_array($st)) {
            continue;
        }
        if ($video === null && ($st['codec_type'] ?? '') === 'video') {
            $video = $st;
        } elseif ($audio === null && ($st['codec_type'] ?? '') === 'audio') {
            $audio = $st;
        }
    }
    if ($video === null) {
        return null;
    }
    $seconds = (float)($d['format']['duration'] ?? $video['duration'] ?? 0);
    if (!is_finite($seconds) || $seconds <= 0) {
        return null;
    }
    return [
        'duration_ms' => (int)round($seconds * 1000),
        'vcodec'      => strtolower((string)($video['codec_name'] ?? '')),
        'acodec'      => strtolower((string)($audio['codec_name'] ?? '')),
        'width'       => (int)($video['width'] ?? 0),
        'height'      => (int)($video['height'] ?? 0),
        'format'      => strtolower((string)($d['format']['format_name'] ?? '')),
    ];
}

/** Measures a stored video; null when ffprobe is missing or the file is unreadable. */
function probe_video(string $path): ?array
{
    $bin = ffprobe_binary();
    if ($bin === null || !is_file($path)) {
        return null;
    }
    $cmd = with_timeout(ffprobe_command($bin, $path), 30);
    if (function_exists('proc_open')) {
        $nullDev = DIRECTORY_SEPARATOR === '\\' ? 'NUL' : '/dev/null';
        $pipes = [];
        $proc = @proc_open($cmd, [0 => ['file', $nullDev, 'r'], 1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
        if (is_resource($proc)) {
            $stdout = stream_get_contents($pipes[1]);
            fclose($pipes[1]);
            stream_get_contents($pipes[2]);
            fclose($pipes[2]);
            $code = proc_close($proc);
            return $code === 0 ? parse_ffprobe_output((string)$stdout) : null;
        }
    }
    if (!function_exists('exec')) {
        return null;
    }
    $out = [];
    $code = 1;
    $redir = DIRECTORY_SEPARATOR === '\\' ? ' 2>NUL' : ' 2>/dev/null';
    @exec($cmd . $redir, $out, $code);
    return $code === 0 ? parse_ffprobe_output(implode("\n", $out)) : null;
}

/**
 * What delivery needs for a probed video: 'transcode' (re-encode to
 * H.264/AAC MP4), 'remux' (already H.264 in MP4: only faststart). Pure.
 */
function video_delivery_plan(array $probe): string
{
    $mp4 = str_contains((string)$probe['format'], 'mp4');
    $okV = in_array((string)$probe['vcodec'], USTANOMI_VIDEO_OK_VCODECS, true);
    $okA = in_array((string)$probe['acodec'], USTANOMI_VIDEO_OK_ACODECS, true);
    return $mp4 && $okV && $okA ? 'remux' : 'transcode';
}

/** The ffmpeg command for [video_delivery_plan]: H.264 high 4.1, <= 1080 px tall, AAC 128k, faststart. */
function ffmpeg_delivery_command(string $bin, string $in, string $out, string $plan): string
{
    $codec = $plan === 'remux'
        ? ' -c copy'
        : ' -c:v libx264 -preset veryfast -crf 23 -profile:v high -level 4.1 -pix_fmt yuv420p'
            . ' -vf ' . escapeshellarg("scale='min(1080,iw)':-2")
            . ' -c:a aac -b:a 128k -ac 2';
    return escapeshellarg($bin)
        . ' -hide_banner -loglevel error -nostdin -y'
        . ' -i ' . escapeshellarg($in)
        . ' -map 0:v:0 -map 0:a:0? -map_metadata -1 -map_metadata:s -1 -map_chapters -1'
        . $codec
        . ' -movflags +faststart -f mp4 '
        . escapeshellarg($out);
}

/**
 * Makes the stored video at $path playable everywhere (see the section
 * comment). Returns the new file name (always .mp4) with its mime and size,
 * or null when ffmpeg is unavailable or the run failed: the original then
 * stays as it was. Never throws.
 * @return array{stored_filename:string, mime:string, size:int, plan:string}|null
 */
function make_video_streamable(string $path, ?array $probe = null): ?array
{
    $bin = ffmpeg_binary();
    if ($bin === null || !function_exists('exec') || !is_file($path)) {
        return null;
    }
    $probe ??= probe_video($path);
    if ($probe === null) {
        return null;
    }
    $plan = video_delivery_plan($probe);
    $dir  = dirname($path);
    $base = pathinfo($path, PATHINFO_FILENAME);
    $tmp  = $dir . '/' . $base . '.deliver.mp4';
    $out  = [];
    $code = 1;
    @exec(with_timeout(ffmpeg_delivery_command($bin, $path, $tmp, $plan)) . ' 2>&1', $out, $code);
    if ($code !== 0 || !is_file($tmp) || (int)filesize($tmp) <= 0) {
        @unlink($tmp);
        return null;
    }
    $final = $dir . '/' . $base . '.mp4';
    if ($final !== $path) {
        @unlink($path);
    }
    if (!@rename($tmp, $final)) {
        @unlink($tmp);
        return null;
    }
    @chmod($final, 0640);
    return [
        'stored_filename' => $base . '.mp4',
        'mime'            => 'video/mp4',
        'size'            => (int)filesize($final),
        'plan'            => $plan,
    ];
}

/**
 * Duration the server trusts: ffprobe when available, else what the client
 * said. Throws with the Turkish message when it is over $maxMs or unknown.
 * @return array{duration_ms:int, probe:?array, measured:bool}
 */
function trusted_video_duration(string $path, ?int $clientMs, int $maxMs, string $tooLong): array
{
    $probe = probe_video($path);
    if ($probe !== null) {
        if ($probe['duration_ms'] > $maxMs) {
            throw new RuntimeException($tooLong);
        }
        return ['duration_ms' => $probe['duration_ms'], 'probe' => $probe, 'measured' => true];
    }
    if ($clientMs === null || $clientMs <= 0) {
        throw new RuntimeException('Video süresi belirlenemedi; lütfen uygulamayı güncelleyip tekrar deneyin.');
    }
    if ($clientMs > $maxMs) {
        throw new RuntimeException($tooLong);
    }
    return ['duration_ms' => $clientMs, 'probe' => null, 'measured' => false];
}
