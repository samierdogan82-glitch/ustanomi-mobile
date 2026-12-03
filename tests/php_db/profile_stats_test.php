<?php
declare(strict_types=1);

/**
 * Profile header data over HTTP against the local server (T1_BASE_URL,
 * default http://127.0.0.1:8099), signed in with the store-review phone:
 *  - me.php returns followersCount / followingCount / likesCount / postsCount
 *    and bio;
 *  - update_profile stores a bio;
 *  - social.php?action=liked lists the posts the user liked.
 * Fixture rows are tagged PROFSTATS and removed afterwards; the review user's
 * bio is cleared again. Skips cleanly without a local MySQL / review phone.
 *
 * Run: php tests/php_db/profile_stats_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/consent.php';

load_env_file();
$phone = trim(explode(',', (string)getenv('USTANOMI_REVIEW_PHONES'))[0]);
$code = (string)getenv('USTANOMI_REVIEW_OTP');
if (!in_array(getenv('DB_HOST') ?: '', ['127.0.0.1', 'localhost', '::1'], true) || $phone === '' || $code === '') {
    echo "SKIPPED: needs a local DB and USTANOMI_REVIEW_PHONES/USTANOMI_REVIEW_OTP (expected in CI).\n";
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

function httpJson(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_CUSTOMREQUEST => $method, CURLOPT_HTTPHEADER => array_merge(['Content-Type: application/json'], $headers),
        CURLOPT_TIMEOUT => 10,
    ]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
    }
    $raw = curl_exec($ch);
    $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    $json = is_string($raw) ? json_decode($raw, true) : null;
    return ['status' => $status, 'body' => is_array($json) ? $json : ['_raw' => $raw]];
}

$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('send_otp', 'verify_otp', 'update_profile') AND subject LIKE 'ip:127.0.0.1%'");
$jarDir = sys_get_temp_dir() . '/profile-stats-cookies';
@mkdir($jarDir, 0777, true);
$jar = $jarDir . '/me.jar';
@unlink($jar);

// Sign in (review phone, plain login).
$csrf = (string)(httpJson($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '');
$h = ['X-CSRF-Token: ' . $csrf];
httpJson($jar, 'POST', "$base/api/send_otp.php", ['phone' => $phone, 'purpose' => 'login'], $h);
$login = httpJson($jar, 'POST', "$base/api/verify_otp.php",
    ['phone' => $phone, 'otp' => $code, 'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION], $h);
$me = (int)($login['body']['userId'] ?? 0);
check('signed in', $me > 0);
// Signing in starts a new session, so the token fetched before it is no longer valid.
$h = ['X-CSRF-Token: ' . (string)(httpJson($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')];

$cleanup = static function () use ($pdo, $me): void {
    $x = (int)($pdo->query("SELECT id FROM users WHERE email = 'profstats-x@test.local'")->fetchColumn() ?: 0);
    $pdo->exec("DELETE FROM talent_likes WHERE talent_post_id IN (SELECT id FROM talent_posts WHERE skill_title LIKE 'PROFSTATS%')");
    $pdo->exec("DELETE FROM talent_posts WHERE skill_title LIKE 'PROFSTATS%'");
    if ($x > 0) {
        $pdo->exec("DELETE FROM pro_follows WHERE follower_user_id = $x OR target_user_id = $x");
        $pdo->exec("DELETE FROM users WHERE id = $x");
    }
    if ($me > 0) {
        $pdo->exec("UPDATE users SET bio = NULL WHERE id = $me");
    }
};

try {
    $cleanup();
    $pdo->exec("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES ('profstats-x@test.local', '', 'x', 'PROFSTATS X', 'MASTER')");
    $x = (int)$pdo->lastInsertId();
    $post = $pdo->prepare('INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description, likes_count) VALUES (:u, "h", :t, "", :l)');
    $post->execute([':u' => $me, ':t' => 'PROFSTATS mine 1', ':l' => 7]);
    $post->execute([':u' => $me, ':t' => 'PROFSTATS mine 2', ':l' => 5]);
    $post->execute([':u' => $x, ':t' => 'PROFSTATS theirs', ':l' => 0]);
    $theirs = (int)$pdo->lastInsertId();
    $pdo->exec("INSERT INTO pro_follows (follower_user_id, target_user_id) VALUES ($x, $me), ($me, $x)");
    $pdo->exec("INSERT INTO talent_likes (user_id, talent_post_id) VALUES ($me, $theirs)");

    $u = httpJson($jar, 'GET', "$base/api/me.php")['body']['user'] ?? [];
    $before = static fn(string $k): int => (int)($u[$k] ?? -1);
    check('followersCount counts who follows me', $before('followersCount') >= 1);
    check('followingCount counts whom I follow', $before('followingCount') >= 1);
    check('likesCount sums likes on my posts', $before('likesCount') >= 12);
    check('postsCount counts my visible posts', $before('postsCount') >= 2);
    check('bio starts empty', array_key_exists('bio', $u) && $u['bio'] === null);

    $upd = httpJson($jar, 'POST', "$base/api/me.php",
        ['action' => 'update_profile', 'fullName' => (string)($u['fullName'] ?? 'Test Kullanıcı'), 'bio' => 'Merhaba, düğün fotoğrafçısıyım.'], $h);
    check('update_profile stores the bio', ($upd['body']['user']['bio'] ?? null) === 'Merhaba, düğün fotoğrafçısıyım.');

    $liked = httpJson($jar, 'GET', "$base/api/social.php?action=liked")['body']['posts'] ?? [];
    check('liked lists the post I liked', in_array($theirs, array_map(static fn(array $p): int => (int)($p['id'] ?? 0), $liked), true));
} finally {
    $cleanup();
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
