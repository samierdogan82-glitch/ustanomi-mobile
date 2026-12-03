<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: an account that is not a pro can publish a story, and
 * the home strip shows it only to its followers (api/stories.php create /
 * feed / pro). Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/customer_story_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/auth-sessions.php';
load_env_file();
$host = getenv('DB_HOST') ?: '';
if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
    echo "SKIPPED: no local DB_HOST configured (this is expected in CI).\n";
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
$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();

/** JSON call, or multipart when $body holds a CURLFile. */
function call(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $multipart = $body !== null && array_filter($body, static fn($v): bool => $v instanceof CURLFile) !== [];
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_HTTPHEADER => array_merge($multipart ? [] : ['Content-Type: application/json'], $headers), CURLOPT_TIMEOUT => 15]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, $multipart ? $body : json_encode($body, JSON_UNESCAPED_UNICODE));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}
function sign_in(PDO $pdo, string $base, int $userId, string $name): array
{
    $jar = sys_get_temp_dir() . "/cstory-test-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}

$cleanup = static function () use ($pdo): void {
    $files = $pdo->query("SELECT s.media_filename FROM pro_stories s JOIN users u ON u.id = s.author_user_id
        WHERE u.email LIKE 'cstory-test-%@test.local'")->fetchAll(PDO::FETCH_COLUMN);
    foreach ($files as $f) {
        if (preg_match('/^[A-Za-z0-9._-]+$/', (string)$f) === 1) {
            @unlink(__DIR__ . '/../../uploads/stories/' . $f);
        }
    }
    $pdo->exec("DELETE FROM users WHERE email LIKE 'cstory-test-%@test.local'");
};
$cleanup();
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('story_create', 'session_refresh')");
$mk = static function (string $tag, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role, handle) VALUES (:e, '5550008888', 'x', :n, :r, :h)")
        ->execute([':e' => "cstory-test-$tag@test.local", ':n' => "Hikaye $tag", ':r' => $role, ':h' => "cstorytest$tag"]);
    return (int)$pdo->lastInsertId();
};
$cust     = $mk('cust', 'CUSTOMER');
$follower = $mk('follower', 'CUSTOMER');
$stranger = $mk('stranger', 'CUSTOMER');
$pro      = $mk('pro', 'MASTER');
$pdo->prepare('INSERT INTO pro_follows (follower_user_id, target_user_id) VALUES (:f, :p)')->execute([':f' => $follower, ':p' => $cust]);
// A pro's story, written straight to the table (the strip only needs the row).
$pdo->prepare("INSERT INTO pro_stories (author_user_id, media_type, media_filename, media_mime, media_size_bytes, duration_ms, caption, audience, created_at, expires_at)
    VALUES (:u, 'IMAGE', 'cstory-test-pro.png', 'image/png', 68, 5000, 'pro', 'PUBLIC', UTC_TIMESTAMP(), UTC_TIMESTAMP() + INTERVAL 1 DAY)")->execute([':u' => $pro]);

// A 16x16 grey PNG built by hand, so the test needs no GD.
$chunk = static fn(string $type, string $data): string => pack('N', strlen($data)) . $type . $data . pack('N', crc32($type . $data));
$png = sys_get_temp_dir() . '/cstory-test.png';
file_put_contents($png, hex2bin('89504e470d0a1a0a') . $chunk('IHDR', pack('NNCCCCC', 16, 16, 8, 0, 0, 0, 0))
    . $chunk('IDAT', (string)gzcompress(str_repeat(chr(0) . str_repeat(chr(128), 16), 16))) . $chunk('IEND', ''));

$guest = sys_get_temp_dir() . '/cstory-test-guest.jar';
@unlink($guest);
[$jarC, $hC] = sign_in($pdo, $base, $cust, 'c');
[$jarF]      = sign_in($pdo, $base, $follower, 'f');
[$jarS]      = sign_in($pdo, $base, $stranger, 's');
$url = "$base/api/stories.php";
/** @return list<int> owners in the viewer's strip, limited to this test's accounts */
$strip = static function (string $jar) use ($url, $cust, $pro): array {
    $owners = array_map(static fn(array $g): int => (int)($g['proUserId'] ?? 0), call($jar, 'GET', "$url?action=feed")['body']['groups'] ?? []);
    $mine = array_values(array_intersect($owners, [$cust, $pro]));
    sort($mine);
    return $mine;
};
$both = [$cust, $pro];
sort($both);

// --- A customer publishes a story ---
$r = call($jarC, 'POST', $url, ['action' => 'create', 'caption' => 'ilk hikayem', 'audience' => 'PUBLIC', 'media' => new CURLFile($png, 'image/png', 's.png')], $hC);
check('a customer publishes a story', $r['code'] === 201 && ($r['body']['status'] ?? '') === 'ok');
check('the row belongs to the customer', (int)$pdo->query("SELECT COUNT(*) FROM pro_stories WHERE author_user_id = $cust AND moderation_state = 'VISIBLE'")->fetchColumn() === 1);

// --- Who gets it in the home strip ---
check('the owner sees their own story', $strip($jarC) === $both);
check('a follower sees it', $strip($jarF) === $both);
check('a stranger sees only the pro', $strip($jarS) === [$pro]);
check('a guest sees only the pro', $strip($guest) === [$pro]);

// --- The profile shows it to any visitor ---
$g = call($jarS, 'GET', "$url?action=pro&proUserId=$cust")['body']['group'] ?? null;
check('the profile shows the story to a visitor', is_array($g) && count($g['stories'] ?? []) === 1 && ($g['handle'] ?? '') === '@cstorytestcust');

// --- Following brings it into the strip ---
$pdo->prepare('INSERT INTO pro_follows (follower_user_id, target_user_id) VALUES (:f, :p)')->execute([':f' => $stranger, ':p' => $cust]);
check('after following, the stranger sees it', $strip($jarS) === $both);

$cleanup();
@unlink($png);
echo PHP_EOL . ($failures === 0 ? 'ALL PASSED' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
