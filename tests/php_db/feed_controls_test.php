<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: "İlgilenmiyorum" and the personalisation setting
 * (api/talent_feed.php action=not_interested, api/notifications.php
 * action=set_feed_personal; server with USTANOMI_FEED_RANK=1 and
 * USTANOMI_FEED_PERSONAL=1). Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/feed_controls_test.php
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
    $jar = sys_get_temp_dir() . "/ctl-test-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}
function feed_ids(string $jar, string $base, string $q = ''): array
{
    return array_map(static fn(array $t): int => (int)$t['id'], call($jar, 'GET', "$base/api/talent_feed.php?scope=foryou$q")['body']['talents'] ?? []);
}

$pdo->exec('DELETE FROM talent_posts');
$pdo->exec("DELETE FROM users WHERE email LIKE 'ctl-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('session_refresh', 'not_interested')");
$mk = static function (string $tag, string $role = 'CUSTOMER') use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550009999', 'x', 'Ctl Test', :r)")
        ->execute([':e' => "ctl-test-$tag@test.local", ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$mkPro = static function (string $tag, string $cluster) use ($pdo, $mk): int {
    $id = $mk($tag, 'MASTER');
    $pdo->prepare('INSERT INTO pro_social_profiles (user_id, handle, cluster_code, profession_title, city) VALUES (:u, :h, :c, "Usta", "Ankara")')
        ->execute([':u' => $id, ':h' => "ctltest$tag", ':c' => $cluster]);
    return $id;
};
$viewer = $mk('viewer');
$other  = $mk('other');
$homePro = $mkPro('h', 'HOME_TECH');
$autoPro = $mkPro('a', 'AUTO_LOGISTICS');
$post = static function (int $pro, string $cluster, float $score) use ($pdo): int {
    $pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description, video_filename, rank_score, rank_updated_at)
                   VALUES (:u, '@ctl', :c, 'Başlık', 'd', :f, :s, NOW())")
        ->execute([':u' => $pro, ':c' => $cluster, ':f' => bin2hex(random_bytes(8)) . '.mp4', ':s' => $score]);
    return (int)$pdo->lastInsertId();
};
$h1 = $post($homePro, 'HOME_TECH', 100);
$h2 = $post($homePro, 'HOME_TECH', 90);
$a1 = $post($autoPro, 'AUTO_LOGISTICS', 95);
$a2 = $post($autoPro, 'AUTO_LOGISTICS', 85);
[$jar, $h] = sign_in($pdo, $base, $viewer, 'v');
[$jarO, $hO] = sign_in($pdo, $base, $other, 'o');
[$jarP, $hP] = sign_in($pdo, $base, $homePro, 'p');
$feedUrl = "$base/api/talent_feed.php";
$prefsUrl = "$base/api/notifications.php";

// --- Setting: on by default, readable, switchable. ---
check('personalisation is on by default', (call($jar, 'GET', "$prefsUrl?action=prefs")['body']['feedPersonal'] ?? null) === true);
// A like gives the viewer an interest in HOME_TECH.
$pdo->prepare('INSERT INTO talent_likes (user_id, talent_post_id) VALUES (:u, :p)')->execute([':u' => $viewer, ':p' => $h2]);
feed_ids($jar, $base);
check('interests are kept while it is on', (int)$pdo->query("SELECT COUNT(*) FROM user_cluster_affinity WHERE user_id = $viewer")->fetchColumn() === 1);

// --- "İlgilenmiyorum" ---
$ni = call($jar, 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => $h1], $h);
check('marking a post works', $ni['code'] === 200 && ($ni['body']['notInterested'] ?? null) === true && ($ni['body']['stored'] ?? null) === true);
check('the post is gone from that viewer\'s feed', !in_array($h1, feed_ids($jar, $base), true));
check('other viewers and guests still see it', in_array($h1, feed_ids($jarO, $base), true)
    && in_array($h1, feed_ids(sys_get_temp_dir() . '/ctl-test-guest.jar', $base), true));
check('marking twice stores one row', call($jar, 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => $h1], $h)['code'] === 200
    && (int)$pdo->query("SELECT COUNT(*) FROM post_not_interested WHERE user_id = $viewer")->fetchColumn() === 1);
check('it counts against the cluster', !isset(array_flip($pdo->query("SELECT cluster_code FROM user_cluster_affinity WHERE user_id = $viewer")->fetchAll(PDO::FETCH_COLUMN))['HOME_TECH']));
check('a pro cannot mark their own post', call($jarP, 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => $h1], $hP)['code'] === 200
    && (int)$pdo->query("SELECT COUNT(*) FROM post_not_interested WHERE user_id = $homePro")->fetchColumn() === 0);
check('a guest cannot mark (401)', call(sys_get_temp_dir() . '/ctl-test-guest.jar', 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => $a1],
    ['X-CSRF-Token: ' . (string)(call(sys_get_temp_dir() . '/ctl-test-guest.jar', 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')])['code'] === 401);
check('a bad id is rejected (400)', call($jar, 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => 'x'], $h)['code'] === 400
    && call($jar, 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => $a1, 'on' => 'yes'], $h)['code'] === 400);
check('undo brings the post back', call($jar, 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => $h1, 'on' => false], $h)['code'] === 200
    && in_array($h1, feed_ids($jar, $base), true));
call($jar, 'POST', $feedUrl, ['action' => 'not_interested', 'talentPostId' => $h1], $h);

// --- Switching personalisation off ---
$off = call($jar, 'POST', $prefsUrl, ['action' => 'set_feed_personal', 'enabled' => false], $h);
check('switching off answers the new value', $off['code'] === 200 && ($off['body']['feedPersonal'] ?? null) === false);
check('what was derived about the viewer is deleted', (int)$pdo->query("SELECT COUNT(*) FROM user_cluster_affinity WHERE user_id = $viewer")->fetchColumn() === 0
    && (int)$pdo->query("SELECT COUNT(*) FROM user_feed_profiles WHERE user_id = $viewer")->fetchColumn() === 0);
$plain = feed_ids($jar, $base);
check('the feed is the plain quality order, minus the marked post', $plain === [$a1, $h2, $a2]);
check('nothing is derived again while it is off', (int)$pdo->query("SELECT COUNT(*) FROM user_feed_profiles WHERE user_id = $viewer")->fetchColumn() === 0);
check('the setting is remembered', (call($jar, 'GET', "$prefsUrl?action=prefs")['body']['feedPersonal'] ?? null) === false);
check('the other user is unaffected', (call($jarO, 'GET', "$prefsUrl?action=prefs")['body']['feedPersonal'] ?? null) === true);
check('a non-boolean value is rejected (400)', call($jar, 'POST', $prefsUrl, ['action' => 'set_feed_personal', 'enabled' => 'no'], $h)['code'] === 400);
call($jar, 'POST', $prefsUrl, ['action' => 'set_feed_personal', 'enabled' => true], $h);
feed_ids($jar, $base);
check('switching back on derives interests again', (int)$pdo->query("SELECT COUNT(*) FROM user_feed_profiles WHERE user_id = $viewer")->fetchColumn() === 1);

// --- Removed with the account / the post. ---
$pdo->exec("DELETE FROM talent_posts WHERE id = $h1");
check('marks go with the post', (int)$pdo->query("SELECT COUNT(*) FROM post_not_interested WHERE talent_post_id = $h1")->fetchColumn() === 0);

$pdo->exec('DELETE FROM talent_posts');
$pdo->exec("DELETE FROM users WHERE email LIKE 'ctl-test-%@test.local'");
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
