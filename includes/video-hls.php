<?php

declare(strict_types=1);

/**
 * HLS renditions of showcase videos, so playback can drop to a lighter
 * stream on a slow connection instead of stalling on the single MP4.
 *
 * A post is queued at upload (hls_state PENDING), converted by the cron
 * worker scripts/transcode-hls.php into uploads/hls/<dir>/ (720p and 480p,
 * 4-second segments, plus master.m3u8) and then served as `hlsUrl` next to
 * `videoUrl`. The MP4 always stays: it is the fallback for the web, for old
 * app versions and for posts that are not converted (yet).
 *
 * Switched on with USTANOMI_HLS=1 after the migration is applied.
 * The pure functions are tested in tests/php/video_hls_test.php.
 */

require_once __DIR__ . '/video-upload.php';

/** Tallest first. Bitrates in kbit/s. */
const HLS_RENDITIONS = [
    ['name' => '720p', 'height' => 720, 'video_kbps' => 2500, 'audio_kbps' => 128],
    ['name' => '480p', 'height' => 480, 'video_kbps' => 1000, 'audio_kbps' => 96],
];
const HLS_SEGMENT_SECONDS = 4;
const HLS_MAX_ATTEMPTS    = 3;
/** One conversion may take this long before it is killed (two renditions of a 60 s clip). */
const HLS_TIMEOUT_S       = 300;

function hls_enabled(): bool
{
    return getenv('USTANOMI_HLS') === '1';
}

/** Extra SELECT columns for a post row; empty until HLS is switched on (the columns come with the migration). */
function hls_columns_sql(string $prefix = ''): string
{
    if (!hls_enabled() || preg_match('/^([a-z_]+\.)?$/', $prefix) !== 1) {
        return '';
    }
    return ", {$prefix}hls_state, {$prefix}hls_dir";
}

/** Folder name of one post's renditions under uploads/hls/. */
function hls_new_dir_name(): string
{
    return bin2hex(random_bytes(16));
}

function hls_valid_dir(mixed $dir): bool
{
    return is_string($dir) && preg_match('/^[a-f0-9]{32}$/', $dir) === 1;
}

/** Absolute URL of the master playlist; null for anything unexpected. */
function showcase_hls_url(?string $dir): ?string
{
    return hls_valid_dir($dir) ? uploads_public_base() . '/uploads/hls/' . $dir . '/master.m3u8' : null;
}

/** `hlsUrl` for a post row: only when switched on and the conversion finished. */
function hls_url_for_row(array $row): ?string
{
    if (!hls_enabled() || ($row['hls_state'] ?? '') !== 'READY') {
        return null;
    }
    return showcase_hls_url(isset($row['hls_dir']) ? (string)$row['hls_dir'] : null);
}

/**
 * Which renditions to make for a source of this size. Never upscales: a
 * 480p source gets one 480p stream; anything smaller gets one stream at its
 * own height. Widths keep the aspect ratio and are even (H.264 needs that).
 *
 * @return list<array{name: string, height: int, width: int, video_kbps: int, audio_kbps: int}>
 */
function hls_renditions_for(int $sourceWidth, int $sourceHeight): array
{
    if ($sourceWidth <= 0 || $sourceHeight <= 0) {
        return [];
    }
    $even = static fn(float $v): int => max(2, (int)(round($v / 2) * 2));
    $out = [];
    foreach (HLS_RENDITIONS as $r) {
        if ($r['height'] <= $sourceHeight) {
            $out[] = $r + ['width' => $even($sourceWidth * $r['height'] / $sourceHeight)];
        }
    }
    if ($out === []) {
        $smallest = HLS_RENDITIONS[count(HLS_RENDITIONS) - 1];
        $h = $even($sourceHeight);
        $out[] = ['name' => $h . 'p', 'height' => $h, 'width' => $even($sourceWidth * $h / $sourceHeight),
            'video_kbps' => $smallest['video_kbps'], 'audio_kbps' => $smallest['audio_kbps']];
    }
    return $out;
}

/**
 * The ffmpeg command for one rendition: H.264 main + AAC stereo, a keyframe
 * at every segment start so players can switch streams cleanly.
 *
 * @param array{name: string, height: int, video_kbps: int, audio_kbps: int} $r
 */
function ffmpeg_hls_command(string $bin, string $in, string $outDir, array $r): string
{
    $name = preg_replace('/[^a-z0-9]/', '', strtolower((string)$r['name']));
    // Windows escapeshellarg replaces percent signs. Append only the fixed
    // ffmpeg sequence pattern inside the closing quote of the escaped path.
    $prefix = escapeshellarg($outDir . '/' . $name . '_');
    $segments = substr_replace($prefix, '%03d.ts', -1, 0);
    $gop  = HLS_SEGMENT_SECONDS * 30; // also forced by time below, for other frame rates
    return escapeshellarg($bin) . ' -hide_banner -loglevel error -y -i ' . escapeshellarg($in)
        . ' -map 0:v:0 -map 0:a:0? -map_metadata -1 -map_metadata:s -1 -map_chapters -1'
        . ' -vf ' . escapeshellarg('scale=-2:' . (int)$r['height'])
        . ' -c:v libx264 -preset veryfast -profile:v main -pix_fmt yuv420p'
        . ' -b:v ' . (int)$r['video_kbps'] . 'k -maxrate ' . (int)round($r['video_kbps'] * 1.2) . 'k -bufsize ' . (int)$r['video_kbps'] * 2 . 'k'
        . ' -g ' . $gop . ' -keyint_min ' . $gop . ' -sc_threshold 0'
        . ' -force_key_frames ' . escapeshellarg('expr:gte(t,n_forced*' . HLS_SEGMENT_SECONDS . ')')
        . ' -c:a aac -b:a ' . (int)$r['audio_kbps'] . 'k -ac 2'
        . ' -f hls -hls_time ' . HLS_SEGMENT_SECONDS . ' -hls_playlist_type vod -hls_flags independent_segments'
        . ' -hls_segment_filename ' . $segments
        . ' ' . escapeshellarg($outDir . '/' . $name . '.m3u8');
}

/**
 * The master playlist listing the renditions, tallest first. Pure.
 *
 * @param list<array{name: string, height: int, width: int, video_kbps: int, audio_kbps: int}> $renditions
 */
function hls_master_playlist(array $renditions): string
{
    $lines = ['#EXTM3U', '#EXT-X-VERSION:3', '#EXT-X-INDEPENDENT-SEGMENTS'];
    foreach ($renditions as $r) {
        $name = preg_replace('/[^a-z0-9]/', '', strtolower((string)$r['name']));
        // Peak bits per second the player must be able to carry (video peak + audio).
        $bandwidth = (int)round(((int)$r['video_kbps'] * 1.2 + (int)$r['audio_kbps']) * 1000);
        $lines[] = '#EXT-X-STREAM-INF:BANDWIDTH=' . $bandwidth
            . ',RESOLUTION=' . (int)$r['width'] . 'x' . (int)$r['height']
            . ',CODECS="avc1.4d401f,mp4a.40.2"';
        $lines[] = $name . '.m3u8';
    }
    return implode("\n", $lines) . "\n";
}

/** Runs ffmpeg for one rendition; true when the playlist and at least one segment exist. */
function hls_encode_rendition(string $in, string $outDir, array $rendition): bool
{
    $bin = ffmpeg_binary();
    if ($bin === null) {
        return false;
    }
    $out = [];
    $code = 1;
    @exec(with_timeout(ffmpeg_hls_command($bin, $in, $outDir, $rendition), HLS_TIMEOUT_S) . ' 2>&1', $out, $code);
    return $code === 0;
}

/** Removes a rendition folder and everything in it (only ever a folder this code created). */
function hls_remove_dir(string $hlsRoot, string $dir): void
{
    if (!hls_valid_dir($dir)) {
        return;
    }
    $path = $hlsRoot . '/' . $dir;
    foreach (glob($path . '/*') ?: [] as $f) {
        @unlink($f);
    }
    @rmdir($path);
}

/**
 * Converts one queued post. $probe and $encode are injectable so the flow
 * is tested without ffmpeg; by default they are ffprobe and ffmpeg.
 *
 * On success the post becomes READY with its folder. On failure the folder
 * is removed and the post goes back to PENDING until HLS_MAX_ATTEMPTS, then
 * FAILED (it keeps playing as MP4 either way).
 *
 * @param array{id: int|string, video_filename: ?string} $post
 * @return 'READY'|'PENDING'|'FAILED'|'SKIPPED'
 */
function hls_transcode_post(PDO $pdo, array $post, string $videoDir, string $hlsRoot, ?callable $probe = null, ?callable $encode = null): string
{
    $probe  ??= 'probe_video';
    $encode ??= 'hls_encode_rendition';
    $id   = (int)$post['id'];
    $file = (string)($post['video_filename'] ?? '');
    $src  = $videoDir . '/' . $file;

    $fail = static function (string $why) use ($pdo, $id): string {
        $pdo->prepare(
            // MySQL applies SET left to right: hls_attempts is already the new count below.
            'UPDATE talent_posts SET hls_attempts = hls_attempts + 1,
                    hls_state = IF(hls_attempts >= ' . HLS_MAX_ATTEMPTS . ', "FAILED", "PENDING"),
                    hls_dir = NULL, hls_updated_at = NOW()
             WHERE id = :id'
        )->execute([':id' => $id]);
        error_log("hls: post $id failed: $why");
        $st = $pdo->prepare('SELECT hls_state FROM talent_posts WHERE id = :id');
        $st->execute([':id' => $id]);
        return (string)$st->fetchColumn() === 'FAILED' ? 'FAILED' : 'PENDING';
    };

    $isVideoName = preg_match('/^[a-f0-9]{32}\.(mp4|mov|3gp)$/', $file) === 1;
    if (!$isVideoName || !is_file($src)) {
        // Nothing to convert: stop asking. A photo post goes back to NONE; a
        // video whose file is gone becomes FAILED, so a backfill does not
        // queue it again on every run.
        $pdo->prepare('UPDATE talent_posts SET hls_state = :s, hls_updated_at = NOW() WHERE id = :id')
            ->execute([':s' => $isVideoName ? 'FAILED' : 'NONE', ':id' => $id]);
        return 'SKIPPED';
    }
    $info = $probe($src);
    $renditions = is_array($info) ? hls_renditions_for((int)($info['width'] ?? 0), (int)($info['height'] ?? 0)) : [];
    if ($renditions === []) {
        return $fail('could not measure the source');
    }
    $dir = hls_new_dir_name();
    $out = $hlsRoot . '/' . $dir;
    if (!is_dir($out) && !@mkdir($out, 0750, true)) {
        return $fail('could not create ' . $out);
    }
    foreach ($renditions as $r) {
        $name = preg_replace('/[^a-z0-9]/', '', strtolower($r['name']));
        $ok = $encode($src, $out, $r) === true
            && is_file("$out/$name.m3u8") && (int)filesize("$out/$name.m3u8") > 0
            && (glob("$out/{$name}_*.ts") ?: []) !== [];
        if (!$ok) {
            hls_remove_dir($hlsRoot, $dir);
            return $fail('rendition ' . $r['name'] . ' was not produced');
        }
    }
    if (@file_put_contents("$out/master.m3u8", hls_master_playlist($renditions)) === false) {
        hls_remove_dir($hlsRoot, $dir);
        return $fail('could not write the master playlist');
    }
    foreach (glob($out . '/*') ?: [] as $f) {
        @chmod($f, 0640);
    }
    // Only if the post is still waiting: it may have been deleted or re-queued meanwhile.
    $upd = $pdo->prepare(
        'UPDATE talent_posts SET hls_state = "READY", hls_dir = :d, hls_updated_at = NOW()
         WHERE id = :id AND moderation_state = "VISIBLE" AND hls_state = "PENDING" AND video_filename = :f'
    );
    $upd->execute([':d' => $dir, ':id' => $id, ':f' => $file]);
    if ($upd->rowCount() !== 1) {
        hls_remove_dir($hlsRoot, $dir);
        return 'SKIPPED';
    }
    return 'READY';
}

/**
 * Oldest queued video posts, a few at a time.
 *
 * @return list<array{id: int, video_filename: ?string}>
 */
function hls_pending_posts(PDO $pdo, int $limit = 3): array
{
    $limit = max(1, min(50, $limit));
    return $pdo->query(
        'SELECT id, video_filename FROM talent_posts
         WHERE hls_state = "PENDING" AND moderation_state = "VISIBLE"
         ORDER BY hls_updated_at IS NOT NULL, hls_updated_at ASC, id ASC LIMIT ' . $limit
    )->fetchAll(PDO::FETCH_ASSOC);
}

/**
 * Queues videos uploaded before HLS was switched on, newest first. Only
 * visible video posts that were never queued (NONE). Returns how many.
 */
function hls_queue_backfill(PDO $pdo, int $limit = 100): int
{
    $limit = max(1, min(5000, $limit));
    return (int)$pdo->exec(
        'UPDATE talent_posts SET hls_state = "PENDING", hls_attempts = 0, hls_updated_at = NULL
         WHERE hls_state = "NONE" AND moderation_state = "VISIBLE"
           AND media_type = "VIDEO" AND video_filename IS NOT NULL
         ORDER BY id DESC LIMIT ' . $limit
    );
}

/** Gives posts that failed three times another three attempts (after fixing ffmpeg, disk space, ...). */
function hls_requeue_failed(PDO $pdo, int $limit = 100): int
{
    $limit = max(1, min(5000, $limit));
    return (int)$pdo->exec(
        'UPDATE talent_posts SET hls_state = "PENDING", hls_attempts = 0, hls_updated_at = NULL
         WHERE hls_state = "FAILED" AND moderation_state = "VISIBLE"
           AND media_type = "VIDEO" AND video_filename IS NOT NULL
         ORDER BY id DESC LIMIT ' . $limit
    );
}

/**
 * How many video posts are in each state, for the admin page.
 *
 * @return array{enabled: bool, ready: ?int, pending: ?int, failed: ?int, notQueued: ?int}
 */
function hls_state_counts(PDO $pdo): array
{
    $out = ['enabled' => hls_enabled(), 'ready' => null, 'pending' => null, 'failed' => null, 'notQueued' => null];
    try {
        $rows = $pdo->query(
            'SELECT hls_state, COUNT(*) AS n FROM talent_posts
             WHERE moderation_state = "VISIBLE" AND media_type = "VIDEO" AND video_filename IS NOT NULL
             GROUP BY hls_state'
        )->fetchAll(PDO::FETCH_KEY_PAIR);
    } catch (Throwable $e) {
        return $out; // columns arrive with the migration
    }
    $out['ready']     = (int)($rows['READY'] ?? 0);
    $out['pending']   = (int)($rows['PENDING'] ?? 0);
    $out['failed']    = (int)($rows['FAILED'] ?? 0);
    $out['notQueued'] = (int)($rows['NONE'] ?? 0);
    return $out;
}
