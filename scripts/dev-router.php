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
$defaultWeb = is_file($root . '/flutter_app/build/web/index.html')
    ? $root . '/flutter_app/build/web'
    : $root . '/web_preview_local';
$web  = rtrim((string)(getenv('USTANOMI_WEB_DIR') ?: $defaultWeb), '/\\');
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

// Local Mobile Simulator endpoints (/ _sim/ and /_sim/meta.json).
if ($path === '/_sim') {
    header('Location: /_sim/');
    http_response_code(302);
    return true;
}

if ($path === '/_sim/meta.json') {
    $hotPort = (int)(getenv('USTANOMI_SIM_HOT_PORT') ?: 8767);
    $hotAlive = false;
    $fp = @fsockopen('127.0.0.1', $hotPort, $errno, $errstr, 0.15);
    if (is_resource($fp)) {
        $hotAlive = true;
        fclose($fp);
    }
    $lanIp = trim((string)(getenv('USTANOMI_SIM_LAN_IP') ?: ''));
    if ($lanIp === '') {
        $detected = @gethostbyname((string)gethostname());
        $lanIp = filter_var($detected, FILTER_VALIDATE_IP) ? $detected : '127.0.0.1';
    }
    $headFile = $root . '/.git/HEAD';
    $branch = 'unknown';
    $commit = 'unknown';
    if (is_file($headFile)) {
        $head = trim((string)file_get_contents($headFile));
        if (str_starts_with($head, 'ref: ')) {
            $ref = substr($head, 5);
            $branch = basename($ref);
            $refPath = $root . '/.git/' . $ref;
            if (is_file($refPath)) {
                $commit = substr(trim((string)file_get_contents($refPath)), 0, 7);
            }
        } else {
            $commit = substr($head, 0, 7);
        }
    }
    $indexFile = $web . '/index.html';
    $buildIso = is_file($indexFile) ? gmdate('c', (int)filemtime($indexFile)) : null;
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode([
        'lanIp' => $lanIp,
        'port' => (int)($_SERVER['SERVER_PORT'] ?? 8766),
        'hotPort' => $hotPort,
        'hasHotServer' => $hotAlive,
        'hasWebBuild' => is_file($indexFile),
        'buildTime' => $buildIso,
        'gitBranch' => $branch,
        'gitCommit' => $commit,
        'liveUrl' => 'https://ustanomi.com/app/',
    ], JSON_UNESCAPED_SLASHES);
    return true;
}

if (str_starts_with($path, '/_sim/')) {
    $simRoot = realpath($root . '/simulator');
    $rel = substr($path, 6);
    if ($rel === '' || $rel === false) {
        $rel = 'index.html';
    }
    $candidate = $simRoot ? realpath($simRoot . '/' . $rel) : false;
    if (!$simRoot || !$candidate || !str_starts_with($candidate, $simRoot) || !is_file($candidate)) {
        $candidate = $simRoot ? $simRoot . '/index.html' : '';
    }
    if ($candidate === '' || !is_file($candidate)) {
        http_response_code(404);
        echo "Simulator missing\n";
        return true;
    }
    $ext = strtolower(pathinfo($candidate, PATHINFO_EXTENSION));
    $simTypes = ['html' => 'text/html; charset=utf-8', 'js' => 'text/javascript; charset=utf-8', 'css' => 'text/css', 'svg' => 'image/svg+xml', 'json' => 'application/json'];
    header('Content-Type: ' . ($simTypes[$ext] ?? 'application/octet-stream'));
    header('Cache-Control: no-store');
    readfile($candidate);
    return true;
}

if ($path === '/app') {
    header('Location: /app/');
    http_response_code(302);
    return true;
}

// The Flutter app: serve under /app/ (matching --base-href=/app/) and root fallback.
$webPath = str_starts_with($path, '/app/') ? substr($path, 4) : $path;
$webReal = realpath($web);
$file = ($webReal && $webPath !== '/') ? realpath($webReal . $webPath) : false;
if (!$webReal || !$file || !str_starts_with($file, $webReal) || !is_file($file)) {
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
