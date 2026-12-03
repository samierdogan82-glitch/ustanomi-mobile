<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: liking a post notifies its owner once (NEW_LIKE).
 * Skips cleanly (exit 0) unless DB_HOST is local, so CI never breaks.
 *
 * Run: php tests/php_db/like_notification_test.php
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

function call(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_HTTPHEADER => array_merge(['Content-Type: application/json'], $headers), CURLOPT_TIMEOUT => 10]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}
function sign_in(PDO $pdo, string $base, int $userId, string $name): array
{
    $jar = sys_get_temp_dir() . "/like-test-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}

$pdo->exec("DELETE FROM users WHERE email LIKE 'like-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('social_toggle', 'session_refresh')");
$mk = static function (string $email, string $name, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550003333', 'x', :n, :r)")->execute([':e' => $email, ':n' => $name, ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$owner = $mk('like-test-o@test.local', 'Usta Sahip', 'MASTER');
$fan = $mk('like-test-f@test.local', 'Ayşe Beğenen', 'CUSTOMER');
$blocked = $mk('like-test-b@test.local', 'Engelli Kişi', 'CUSTOMER');
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description) VALUES (:u, '@liketestusta', 'Mutfak dolabı montajı', 'd')")->execute([':u' => $owner]);
$post = (int)$pdo->lastInsertId();
$pdo->prepare('INSERT INTO user_blocks (blocker_user_id, blocked_user_id) VALUES (:a, :b)')->execute([':a' => $owner, ':b' => $blocked]);

[$jarF, $hF] = sign_in($pdo, $base, $fan, 'f');
[$jarO, $hO] = sign_in($pdo, $base, $owner, 'o');
[$jarB, $hB] = sign_in($pdo, $base, $blocked, 'b');
$social = "$base/api/social.php";
$like = static fn(string $jar, array $h, bool $on): array => call($jar, 'POST', $social, ['action' => 'like', 'targetId' => $post, 'on' => $on], $h);
$count = static fn(): int => (int)$pdo->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $owner AND notif_type = 'NEW_LIKE'")->fetchColumn();

$r = $like($jarF, $hF, true);
check('like ok', $r['code'] === 200 && ($r['body']['on'] ?? null) === true);
check('owner notified once', $count() === 1);
$n = $pdo->query("SELECT title, body, deep_link FROM user_notifications WHERE user_id = $owner AND notif_type = 'NEW_LIKE'")->fetch();
check('title names the liker', $n !== false && $n['title'] === 'Ayşe Beğenen videonu beğendi');
check('body is the post title, link opens the profile', $n !== false && $n['body'] === 'Mutfak dolabı montajı' && $n['deep_link'] === '/pro/liketestusta');
$like($jarF, $hF, true);
check('repeat like tap: no second notification', $count() === 1);
$like($jarF, $hF, false);
$like($jarF, $hF, true);
check('unlike then like again within a day: still one', $count() === 1);
check('likes_count is 1', (int)$pdo->query("SELECT likes_count FROM talent_posts WHERE id = $post")->fetchColumn() === 1);

$like($jarO, $hO, true);
check('own like: no notification', $count() === 1);
$like($jarB, $hB, true);
check('blocked user like: no notification', $count() === 1);

// A day later the same person liking again may notify again.
$pdo->exec("UPDATE user_notifications SET created_at = created_at - INTERVAL 2 DAY WHERE user_id = $owner AND notif_type = 'NEW_LIKE'");
$like($jarF, $hF, false);
$like($jarF, $hF, true);
check('after a day: notified again', $count() === 2);

// Muted type: nothing is stored.
$pdo->exec("UPDATE users SET notif_muted = 'NEW_LIKE' WHERE id = $owner");
$pdo->exec("DELETE FROM user_notifications WHERE user_id = $owner");
$like($jarF, $hF, false);
$like($jarF, $hF, true);
check('owner muted likes: no notification', $count() === 0);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
