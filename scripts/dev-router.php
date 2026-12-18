<?php
declare(strict_types=1);

/**
 * LOCAL DEVELOPMENT ONLY: serves the Flutter web build and api/*.php from one
 * origin with PHP's built-in server, so the browser keeps the session cookie
 * (no CORS). Mirrors the .htaccess denies that php -S would otherwise ignore.
 *
 *   php -S 127.0.0.1:8090 -t . scripts/dev-router.php
 *
 * Env: USTANOMI_WEB_DIR (Flutter `build web` output), the DB_* of an isolated
 * local database (see docs/LOCAL_E2E.md). Never point this at production.
 */

if (PHP_SAPI !== 'cli-server') {
    http_response_code(403);
    exit("dev server only\n");
}

$root = dirname(__DIR__);
$web  = rtrim((string)(getenv('USTANOMI_WEB_DIR') ?: $root . '/web_preview_local'), '/\\');
$path = rawurldecode((string)(parse_url((string)($_SERVER['REQUEST_URI'] ?? '/'), PHP_URL_PATH) ?? '/'));

if (str_contains($path, '\\') || preg_match('#//|/\.(?:/|$)#', $path) || str_contains($path, '..') || str_contains($path, "\0")) {
    http_response_code(400);
    return true;
}

// The admin console reads its RBAC policy (no secrets) from includes/; the
// one file under includes/ that is served (same exception in .htaccess).
if ($path === '/includes/admin-rbac-policy.json') {
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    readfile($root . $path);
    return true;
}

// Same denies as .htaccess: private story media, code in uploads, private dirs.
// Case-insensitive: the Windows file system would otherwise serve
// /uploads/STORIES_PRIVATE/... straight from disk.
if (preg_match('#^/uploads/(stories|stories_private|documents|dm|_removed)(/|$)#i', $path) === 1
    || preg_match('#^/uploads/.*\.(php|phtml|phar|pl|py|cgi|sh)$#i', $path) === 1
    || preg_match('#^/(includes|database|scripts|tests|vendor|docs|\.git|\.claude)(/|$)#i', $path) === 1
    || preg_match('#\.(env|sql|md|log|lock)$#i', $path) === 1) {
    http_response_code(403);
    return true;
}

if (preg_match('#^/api/[A-Za-z0-9_/-]+\.php$#', $path) === 1 && is_file($root . $path)) {
    $_SERVER['SCRIPT_NAME']     = $path;
    $_SERVER['SCRIPT_FILENAME'] = $root . $path;
    chdir(dirname($root . $path));
    require $root . $path;
    return true;
}

if (preg_match('#^/uploads/(videos|posters|photos|hls)(/|$)#i', $path)) {
    require $root . '/api/post_media.php';
    return true;
}

// Admin console and the static assets it imports, straight from the repo.
if (preg_match('#^/(admin|www)/#', $path) === 1 && is_file($root . $path)) {
    return false;
}

if (str_starts_with($path, '/uploads/')) {
    return false; // the built-in server sends the file from -t
}

// The Flutter app: a file of the build, else index.html (hash routes).
$file = $web . ($path === '/' ? '/index.html' : $path);
if (!is_file($file)) {
    $file = $web . '/index.html';
}
if (!is_file($file)) {
    http_response_code(404);
    echo "No web build at $web\n";
    return true;
}
$types = [
    'html' => 'text/html; charset=utf-8', 'js' => 'text/javascript', 'mjs' => 'text/javascript',
    'json' => 'application/json', 'css' => 'text/css', 'wasm' => 'application/wasm',
    'png' => 'image/png', 'jpg' => 'image/jpeg', 'svg' => 'image/svg+xml', 'ico' => 'image/x-icon',
    'otf' => 'font/otf', 'ttf' => 'font/ttf', 'woff2' => 'font/woff2', 'bin' => 'application/octet-stream',
];
$ext = strtolower(pathinfo($file, PATHINFO_EXTENSION));
header('Content-Type: ' . ($types[$ext] ?? 'application/octet-stream'));
header('Cache-Control: no-store');
readfile($file);
return true;
