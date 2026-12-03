<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: watch time (api/talent_feed.php action=record_watch,
 * includes/feed-watch.php). Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/feed_watch_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/auth-sessions.php';
require_once __DIR__ . '/../../includes/feed-rank.php';
require_once __DIR__ . '/../../includes/feed-affinity.php';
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
function jar_with_csrf(string $base, string $name): array
{
    $jar = sys_get_temp_dir() . "/watch-test-$name.jar";
    @unlink($jar);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}

$pdo->exec('DELETE FROM talent_posts');
$pdo->exec("DELETE FROM users WHERE email LIKE 'watch-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('session_refresh', 'talent_watch')");
$mk = static function (string $tag, string $role = 'CUSTOMER') use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550001010', 'x', 'Watch Test', :r)")
        ->execute([':e' => "watch-test-$tag@test.local", ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$viewer = $mk('viewer');
$pro    = $mk('pro', 'MASTER');
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description, video_filename, video_duration_ms)
               VALUES (:u, '@w', 'HOME_TECH', 'Video', 'd', 'v.mp4', 10000)")->execute([':u' => $pro]);
$video = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description, media_type)
               VALUES (:u, '@w', 'AUTO_LOGISTICS', 'Foto', 'd', 'PHOTO')")->execute([':u' => $pro]);
$photo = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description, video_filename, moderation_state)
               VALUES (:u, '@w', 'Gizli', 'd', 'h.mp4', 'HIDDEN')")->execute([':u' => $pro]);
$hidden = (int)$pdo->lastInsertId();

[$jar, $h] = jar_with_csrf($base, 'v');
call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $viewer, 'test')]);
$h = ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')];
[$jarP, $hP] = jar_with_csrf($base, 'p');
call($jarP, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $pro, 'test')]);
$hP = ['X-CSRF-Token: ' . (string)(call($jarP, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')];
[$jarG, $hG] = jar_with_csrf($base, 'g');
$url = "$base/api/talent_feed.php";
$watch = static fn(string $jar, array $h, int $post, mixed $ms): array
    => call($jar, 'POST', $url, ['action' => 'record_watch', 'talentPostId' => $post, 'watchedMs' => $ms], $h);
$totals = static fn(int $id): array => array_map('intval', $pdo->query("SELECT watch_count, watch_ms_total, completions_count FROM talent_posts WHERE id = $id")->fetch(PDO::FETCH_NUM));

// --- A short watch, then a longer one the same day. ---
$w1 = $watch($jar, $h, $video, 4000);
check('a 4 s watch of a 10 s video is stored, not complete', $w1['code'] === 200 && ($w1['body']['stored'] ?? null) === true && ($w1['body']['completed'] ?? null) === false);
check('the post totals moved once', $totals($video) === [1, 4000, 0]);
$w2 = $watch($jar, $h, $video, 9500);
check('a longer watch replaces it and completes', ($w2['body']['stored'] ?? null) === true && ($w2['body']['completed'] ?? null) === true);
check('totals grow by the difference only, one watcher, one completion', $totals($video) === [1, 9500, 1]);
check('a shorter report afterwards changes nothing', ($watch($jar, $h, $video, 3000)['body']['stored'] ?? null) === false && $totals($video) === [1, 9500, 1]);
check('re-reporting the same completion does not count twice', ($watch($jar, $h, $video, 9500)['body']['stored'] ?? null) === false && $totals($video) === [1, 9500, 1]);

// --- Bounds and who counts. ---
check('a swipe past is not stored', ($watch($jar, $h, $video, 300)['body']['stored'] ?? null) === false);
check('garbage is not stored', ($watch($jar, $h, $video, 'abc')['body']['stored'] ?? null) === false && $watch($jar, $h, 0, 5000)['code'] === 400);
$big = $watch($jar, $h, $photo, 99999999);
check('an absurd time is capped; a photo completes on time alone', ($big['body']['completed'] ?? null) === true && $totals($photo) === [1, FEED_WATCH_MAX_MS, 1]);
check('the pro\'s own watch does not count', ($watch($jarP, $hP, $video, 9000)['body']['stored'] ?? null) === false && $totals($video)[0] === 1);
check('a hidden post takes no watches', ($watch($jar, $h, $hidden, 9000)['body']['stored'] ?? null) === false);
$g = $watch($jarG, $hG, $video, 9200);
check('a guest counts once per session', ($g['body']['stored'] ?? null) === true && $totals($video) === [2, 18700, 2]
    && $pdo->query("SELECT viewer_user_id FROM talent_post_watches WHERE talent_post_id = $video AND viewer_user_id IS NULL")->rowCount() === 1);
check('without a CSRF token the report is refused', call($jar, 'POST', $url, ['action' => 'record_watch', 'talentPostId' => $video, 'watchedMs' => 5000])['code'] >= 400);

// --- Effect on the score and on interests. ---
$scoreWith = feed_rank_recompute($pdo, 100, false);
$byId = array_column($scoreWith, 'score', 'id');
$pdo->exec("UPDATE talent_posts SET completions_count = 0 WHERE id = $video");
$byIdNoDone = array_column(feed_rank_recompute($pdo, 100, false), 'score', 'id');
check('finished watches raise the quality score', $byId[$video] > $byIdNoDone[$video]);
$aff = feed_affinity_compute($pdo, $viewer);
check('finishing a video is an interest in its cluster', isset($aff['clusters']['HOME_TECH']) && isset($aff['clusters']['AUTO_LOGISTICS']));

// --- Removed with the post and the account. ---
$pdo->exec("DELETE FROM users WHERE id = $viewer");
check('watches go with the account', (int)$pdo->query("SELECT COUNT(*) FROM talent_post_watches WHERE viewer_user_id = $viewer")->fetchColumn() === 0);
$pdo->exec('DELETE FROM talent_posts');
check('and with the post', (int)$pdo->query('SELECT COUNT(*) FROM talent_post_watches')->fetchColumn() === 0);

$pdo->exec("DELETE FROM users WHERE email LIKE 'watch-test-%@test.local'");
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
