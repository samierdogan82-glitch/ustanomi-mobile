<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: admin feed numbers (api/admin/feed_stats.php) and the
 * profile visit counter (api/social.php action=profile).
 * Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/feed_stats_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, ADMIN_TOTP_KEY, T1_BASE_URL.
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/admin-security.php';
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

function call(string $jar, string $method, string $url, ?array $body = null): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_HTTPHEADER => ['Content-Type: application/json'], CURLOPT_TIMEOUT => 10]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}

$pdo->exec('DELETE FROM feed_daily_counters');
$pdo->exec('DELETE FROM talent_posts');
$pdo->exec("DELETE l FROM leads l JOIN users u ON u.id = l.owner_customer_id WHERE u.email LIKE 'stat-test-%@test.local'");
$pdo->exec("DELETE FROM users WHERE email LIKE 'stat-test-%@test.local'");
$pdo->exec("DELETE FROM admin_users WHERE email LIKE 'stat-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket = 'session_refresh'");
$secret = random_bytes(20);
$password = bin2hex(random_bytes(16));
$admin = static function (string $email, string $role) use ($pdo, $secret, $password): void {
    $pdo->prepare('INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active) VALUES (:e, :h, "Stat Test", :r, :s, 1, 1)')
        ->execute([':e' => $email, ':h' => password_hash($password, PASSWORD_DEFAULT), ':r' => $role, ':s' => admin_encrypt_totp_secret($secret)]);
};
$admin('stat-test-admin@test.local', 'SUPER_ADMIN');
$mk = static function (string $tag, string $role = 'CUSTOMER') use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, :phone, 'x', 'Stat Test', :r)")
        ->execute([':e' => "stat-test-$tag@test.local", ':phone' => $tag === 'viewer' ? '+905550002020' : '', ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$viewer = $mk('viewer');
$pro = $mk('pro', 'MASTER');
$pdo->prepare('INSERT INTO pro_social_profiles (user_id, handle, cluster_code, profession_title, city) VALUES (:u, "stattestusta", "HOME_TECH", "Usta", "Ankara")')->execute([':u' => $pro]);
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description, video_filename, views_count, likes_count, work_requests_count,
                                         watch_count, completions_count, rank_score, rank_updated_at)
               VALUES (:u, '@stattestusta', 'HOME_TECH', 'En iyi video', 'd', 'a.mp4', 300, 20, 2, 40, 10, 180.5, NOW())")->execute([':u' => $pro]);
$best = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description, video_filename, rank_score, rank_updated_at) VALUES (:u, '@stattestusta', 'Zayıf', 'd', 'b.mp4', 12, NOW())")->execute([':u' => $pro]);
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description, video_filename, rank_score, moderation_state) VALUES (:u, '@stattestusta', 'Gizli', 'd', 'c.mp4', 999, 'HIDDEN')")->execute([':u' => $pro]);

// Today's activity: 4 views, 2 watches (1 finished), 1 like, 1 save, 1 follow, 1 direct request.
for ($i = 0; $i < 4; $i++) {
    $pdo->prepare('INSERT INTO talent_post_views (talent_post_id, viewer_key, view_date) VALUES (:p, :k, UTC_DATE())')->execute([':p' => $best, ':k' => hash('sha256', "v$i")]);
}
$pdo->prepare('INSERT INTO talent_post_watches (talent_post_id, viewer_key, watch_date, watched_ms, completed) VALUES (:p, :k, UTC_DATE(), 9000, 1), (:p2, :k2, UTC_DATE(), 2000, 0)')
    ->execute([':p' => $best, ':k' => hash('sha256', 'w1'), ':p2' => $best, ':k2' => hash('sha256', 'w2')]);
$pdo->prepare('INSERT INTO talent_likes (user_id, talent_post_id) VALUES (:u, :p)')->execute([':u' => $viewer, ':p' => $best]);
$pdo->prepare('INSERT INTO talent_saves (user_id, talent_post_id) VALUES (:u, :p)')->execute([':u' => $viewer, ':p' => $best]);
$pdo->prepare('INSERT INTO pro_follows (follower_user_id, target_user_id) VALUES (:f, :p)')->execute([':f' => $viewer, ':p' => $pro]);
$pdo->prepare("INSERT INTO leads (owner_customer_id, phone, service_title, category, city, details, target_pro_user_id) VALUES (:u, '+905550002020', 'İş', 'Ev', 'Ankara', 'd', :p)")->execute([':u' => $viewer, ':p' => $pro]);
$pdo->prepare("INSERT INTO leads (owner_customer_id, phone, service_title, category, city, details) VALUES (:u, '+905550002020', 'Açık talep', 'Ev', 'Ankara', 'd')")->execute([':u' => $viewer]);

// --- Profile visits: others count, the owner does not. ---
$guest = sys_get_temp_dir() . '/stat-test-guest.jar';
@unlink($guest);
call($guest, 'GET', "$base/api/social.php?action=profile&handle=stattestusta");
call($guest, 'GET', "$base/api/social.php?action=profile&handle=stattestusta");
$own = sys_get_temp_dir() . '/stat-test-own.jar';
@unlink($own);
call($own, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $pro, 'test')]);
$mine = call($own, 'GET', "$base/api/social.php?action=profile&handle=stattestusta");
check('the owner sees their own profile', ($mine['body']['profile']['isMe'] ?? null) === true);
check('two visits by others are counted, the owner\'s is not',
    (int)$pdo->query("SELECT count FROM feed_daily_counters WHERE metric = 'profile_views' AND stat_date = UTC_DATE()")->fetchColumn() === 2);
call($guest, 'GET', "$base/api/social.php?action=profile&handle=yokboyle");
check('a profile that does not exist is not a visit',
    (int)$pdo->query("SELECT count FROM feed_daily_counters WHERE metric = 'profile_views'")->fetchColumn() === 2);

// --- Admin endpoint ---
$url = "$base/api/admin/feed_stats.php?action=overview";
check('not signed in: refused', call($guest, 'GET', $url)['code'] >= 401);
$jar = sys_get_temp_dir() . '/stat-test-admin.jar';
@unlink($jar);
call($jar, 'POST', "$base/api/admin/auth.php", ['action' => 'login', 'email' => 'stat-test-admin@test.local', 'password' => $password]);
$totp = call($jar, 'POST', "$base/api/admin/auth.php", ['action' => 'totp', 'code' => admin_totp_code($secret, time())]);
check('admin logs in', ($totp['body']['success'] ?? false) === true);
$r = call($jar, 'GET', $url);
$b = $r['body'];
check('overview ok', $r['code'] === 200 && ($b['success'] ?? false) === true && count($b['days'] ?? []) === 14);
$today = $b['days'][0] ?? [];
check('today is the first row', ($today['date'] ?? '') === gmdate('Y-m-d'));
check('today\'s counts', ($today['views'] ?? -1) === 4 && ($today['watches'] ?? -1) === 2 && ($today['completions'] ?? -1) === 1
    && ($today['likes'] ?? -1) === 1 && ($today['saves'] ?? -1) === 1 && ($today['follows'] ?? -1) === 1 && ($today['profile_views'] ?? -1) === 2);
check('only requests that came from a post or a pro are counted', ($today['requests'] ?? -1) === 1);
check('rates per 1,000 views', ($today['requests_per_1000'] ?? null) == 250.0 && ($today['profile_views_per_1000'] ?? null) == 500.0 && ($today['completion_pct'] ?? null) == 50.0);
check('yesterday is all zeros with no rates', ($b['days'][1]['views'] ?? -1) === 0 && array_key_exists('requests_per_1000', $b['days'][1] ?? []) && $b['days'][1]['requests_per_1000'] === null);
$s = $b['summary'] ?? [];
check('summary: visible and scored posts, flags', ($s['visiblePosts'] ?? -1) === 2 && ($s['scoredPosts'] ?? -1) === 2 && is_bool($s['rankEnabled'] ?? null) && is_bool($s['personalEnabled'] ?? null));
$top = $b['top'] ?? [];
check('top posts: best first, hidden excluded', count($top) === 2 && ($top[0]['id'] ?? 0) === $best && ($top[0]['score'] ?? 0) == 180.5
    && ($top[0]['completionPct'] ?? null) == 25.0 && ($top[0]['requests'] ?? -1) === 2);
check('no viewer is identifiable in the answer', !str_contains(json_encode($b), 'stat-test-viewer') && !str_contains(json_encode($b), '5550002020'));
check('POST is refused', call($jar, 'POST', $url, [])['code'] === 405);
check('unknown action is refused', call($jar, 'GET', "$base/api/admin/feed_stats.php?action=dump")['code'] === 400);

$pdo->exec('DELETE FROM feed_daily_counters');
$pdo->exec('DELETE FROM talent_posts');
$pdo->exec("DELETE l FROM leads l JOIN users u ON u.id = l.owner_customer_id WHERE u.email LIKE 'stat-test-%@test.local'");
$pdo->exec("DELETE FROM users WHERE email LIKE 'stat-test-%@test.local'");
$pdo->exec("DELETE FROM admin_users WHERE email LIKE 'stat-test-%@test.local'");
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
