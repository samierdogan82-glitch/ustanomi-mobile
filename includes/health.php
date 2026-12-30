<?php

declare(strict_types=1);

/**
 * Deploy health facts for api/health.php: which commit is running and
 * whether every migration in database/migrations/ was applied. Pure
 * functions, tested without a DB in tests/php/health_test.php.
 */

/** Short commit of the checkout at $root (reads .git, runs nothing); null when unknown. */
function health_git_commit(string $root): ?string
{
    // A normal clone has a .git directory; a `git worktree` has a .git file
    // pointing at its own dir, with the shared refs in that dir's commondir.
    $git = $root . '/.git';
    $common = $git;
    if (is_file($git) && preg_match('/^gitdir: (.+)$/m', (string)@file_get_contents($git), $m) === 1) {
        $git = trim($m[1]);
        $rel = trim((string)@file_get_contents($git . '/commondir'));
        $absolute = $rel !== '' && ($rel[0] === '/' || preg_match('/^[A-Za-z]:/', $rel) === 1);
        $common = $rel === '' ? $git : ($absolute ? $rel : $git . '/' . $rel);
    }
    $head = @file_get_contents($git . '/HEAD');
    if (!is_string($head)) {
        return null;
    }
    $head = trim($head);
    $sha = $head;
    if (str_starts_with($head, 'ref: ')) {
        $ref = substr($head, 5);
        if (preg_match('#^refs/[A-Za-z0-9._/\-]+$#', $ref) !== 1 || str_contains($ref, '..')) {
            return null;
        }
        $sha = trim((string)@file_get_contents($git . '/' . $ref));
        if ($sha === '' && $common !== $git) {
            $sha = trim((string)@file_get_contents($common . '/' . $ref));
        }
        if ($sha === '') {
            // Packed refs: "<sha> <ref>" lines.
            foreach (explode("\n", (string)@file_get_contents($common . '/packed-refs')) as $line) {
                if (str_ends_with(trim($line), ' ' . $ref)) {
                    $sha = substr(trim($line), 0, 40);
                    break;
                }
            }
        }
    }
    return preg_match('/^[0-9a-f]{40}$/', $sha) === 1 ? substr($sha, 0, 7) : null;
}

/** Migration file names (sorted) in $dir. */
function health_migration_files(string $dir): array
{
    $files = array_map('basename', glob($dir . '/*.sql') ?: []);
    sort($files);
    return $files;
}

/**
 * @param list<string> $files   migration files shipped with the code
 * @param list<string> $applied schema_migrations.filename rows
 * @return array{latest: ?string, pending: list<string>}
 */
function health_schema_state(array $files, array $applied): array
{
    $pending = array_values(array_diff($files, $applied));
    $done = array_values(array_intersect($files, $applied));
    return ['latest' => $done === [] ? null : end($done), 'pending' => $pending];
}

/** ok only when the database answers and no shipped migration is missing. */
function health_status(bool $dbOk, array $pending): string
{
    if (!$dbOk) {
        return 'db_down';
    }
    return $pending === [] ? 'ok' : 'migrations_pending';
}

/**
 * Locates an executable binary via env override or PATH scan without
 * spawning a shell process (shared by /api/health.php and media uploads, BD-3).
 */
function health_locate_binary(string $envVar, string $name, ?string $pathOverride = null): ?string
{
    $env = trim((string)(getenv($envVar) ?: ''));
    if ($env !== '') {
        return is_file($env) && (DIRECTORY_SEPARATOR === '\\' || is_executable($env)) ? $env : null;
    }
    $path = $pathOverride ?? (string)(getenv('PATH') ?: '');
    if ($path === '') {
        $path = DIRECTORY_SEPARATOR === '\\' ? '' : '/usr/local/bin:/usr/bin:/bin';
    }
    $candidates = DIRECTORY_SEPARATOR === '\\' ? [$name . '.exe', $name] : [$name];
    foreach (explode(PATH_SEPARATOR, $path) as $dir) {
        $dir = rtrim(trim($dir), '/\\');
        if ($dir === '') {
            continue;
        }
        foreach ($candidates as $file) {
            $full = $dir . DIRECTORY_SEPARATOR . $file;
            if (@is_file($full) && (DIRECTORY_SEPARATOR === '\\' || @is_executable($full))) {
                return $full;
            }
        }
    }
    return null;
}

/**
 * Locates ffprobe without spawning a shell process (shared by /api/health.php
 * and media uploads, ND-5). Precedence:
 *   1. USTANOMI_FFPROBE env override (invalid explicit value returns null)
 *   2. Sibling ffprobe next to located ffmpeg
 *   3. PATH scan
 */
function health_locate_ffprobe(?string $pathOverride = null): ?string
{
    $env = trim((string)(getenv('USTANOMI_FFPROBE') ?: ''));
    if ($env !== '') {
        return is_file($env) && (DIRECTORY_SEPARATOR === '\\' || is_executable($env)) ? $env : null;
    }
    $ffmpeg = health_locate_binary('USTANOMI_FFMPEG', 'ffmpeg', $pathOverride);
    if ($ffmpeg !== null) {
        $ext = DIRECTORY_SEPARATOR === '\\' ? '.exe' : '';
        $sibling = dirname($ffmpeg) . DIRECTORY_SEPARATOR . 'ffprobe' . $ext;
        if (@is_file($sibling) && (DIRECTORY_SEPARATOR === '\\' || @is_executable($sibling))) {
            return $sibling;
        }
    }
    return health_locate_binary('USTANOMI_FFPROBE', 'ffprobe', $pathOverride);
}

/** Boolean wrapper over health_locate_binary(). */
function health_find_binary(string $envVar, string $name, ?string $pathOverride = null): bool
{
    return health_locate_binary($envVar, $name, $pathOverride) !== null;
}

/**
 * Boolean-only media prerequisite summary (no paths, binary names, or shell calls).
 *
 * @param array{gd?:bool,jpeg?:bool,png?:bool,webp?:bool,exif?:bool,exec?:bool,ffmpeg?:bool,ffprobe?:bool}|null $probe
 * @return array{imagesReady:bool, videoReady:bool, exifReady:bool}
 */
function health_media_capabilities(?array $probe = null): array
{
    if ($probe === null) {
        $probe = [
            'gd'      => extension_loaded('gd') && function_exists('imagecreatefromstring'),
            'jpeg'    => function_exists('imagejpeg'),
            'png'     => function_exists('imagepng'),
            'webp'    => function_exists('imagewebp'),
            'exif'    => function_exists('exif_read_data'),
            'exec'    => function_exists('exec'),
            'ffmpeg'  => health_find_binary('USTANOMI_FFMPEG', 'ffmpeg'),
            'ffprobe' => health_locate_ffprobe() !== null,
        ];
    }
    $imagesReady = !empty($probe['gd']) && !empty($probe['jpeg'])
        && !empty($probe['png']) && !empty($probe['webp']);
    $videoReady = !empty($probe['exec']) && !empty($probe['ffmpeg']) && !empty($probe['ffprobe']);
    return [
        'imagesReady' => $imagesReady,
        'videoReady'  => $videoReady,
        'exifReady'   => !empty($probe['exif']),
    ];
}
