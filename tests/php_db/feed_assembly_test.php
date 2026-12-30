<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: personal "Senin için" order (api/talent_feed.php with
 * USTANOMI_FEED_RANK=1 and USTANOMI_FEED_PERSONAL=1 on the test server).
 * Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/feed_assembly_test.php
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
/** @return array{ids: list<int>, next: ?string} */
function page(string $jar, string $base, string $query = ''): array
{
    $r = call($jar, 'GET', "$base/api/talent_feed.php?scope=foryou$query")['body'];
    return ['ids' => array_map(static fn(array $t): int => (int)$t['id'], $r['talents'] ?? []), 'next' => $r['nextCursor'] ?? null];
}

$cleanup = static function () use ($pdo): void {
    $pdo->exec("DELETE l FROM leads l JOIN users u ON u.id = l.owner_customer_id WHERE u.email LIKE 'asm-test-%@test.local'");
    $pdo->exec('DELETE FROM talent_posts');
    $pdo->exec("DELETE FROM users WHERE email LIKE 'asm-test-%@test.local'");
    $pdo->exec("DELETE FROM rate_limits WHERE bucket = 'session_refresh'");
};
$cleanup();
$mk = static function (string $tag, string $role = 'CUSTOMER') use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, :phone, 'x', 'Asm Test', :r)")
        ->execute([':e' => "asm-test-$tag@test.local", ':phone' => $tag === 'viewer' ? '+905550008888' : '', ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$mkPro = static function (string $tag, string $cluster, string $city) use ($pdo, $mk): int {
    $id = $mk($tag, 'MASTER');
    $pdo->prepare('INSERT INTO pro_social_profiles (user_id, handle, cluster_code, profession_title, city) VALUES (:u, :h, :c, "Usta", :ci)')
        ->execute([':u' => $id, ':h' => "asmtest$tag", ':c' => $cluster, ':ci' => $city]);
    return $id;
};
$viewer = $mk('viewer');
$homePros = [$mkPro('h1', 'HOME_TECH', 'Ankara'), $mkPro('h2', 'HOME_TECH', 'Ankara'), $mkPro('h3', 'HOME_TECH', 'Ankara')];
$autoPros = [$mkPro('a1', 'AUTO_LOGISTICS', 'İzmir'), $mkPro('a2', 'AUTO_LOGISTICS', 'İzmir')];
$newPro   = $mkPro('n1', 'EDUCATION', 'Bursa');
$post = static function (int $pro, string $cluster, float $score) use ($pdo): int {
    $pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description, video_filename, rank_score, rank_updated_at)
                   VALUES (:u, '@asm', :c, 'Başlık', 'd', :f, :s, NOW())")
        ->execute([':u' => $pro, ':c' => $cluster, ':f' => bin2hex(random_bytes(8)) . '.mp4', ':s' => $score]);
    return (int)$pdo->lastInsertId();
};
// 18 HOME posts lead on quality, 8 AUTO posts trail closely, one weak EDUCATION post.
$home = $auto = [];
for ($i = 0; $i < 18; $i++) {
    $home[] = $post($homePros[$i % 3], 'HOME_TECH', 200 - $i);
}
for ($i = 0; $i < 8; $i++) {
    $auto[] = $post($autoPros[$i % 2], 'AUTO_LOGISTICS', 160 - $i);
}
$edu = $post($newPro, 'EDUCATION', 5);
$total = 27;

// --- Guest: plain quality order, no personal data involved. ---
$guestJar = sys_get_temp_dir() . '/asm-test-guest.jar';
@unlink($guestJar);
$g = page($guestJar, $base);
check('a guest gets the quality order', array_slice($g['ids'], 0, 5) === array_slice($home, 0, 5) && $g['next'] === '20');

// --- Viewer interested in AUTO, based in İzmir. ---
$pdo->prepare('INSERT INTO pro_follows (follower_user_id, target_user_id) VALUES (:f, :p)')->execute([':f' => $viewer, ':p' => $autoPros[0]]);
$pdo->prepare("INSERT INTO leads (owner_customer_id, phone, service_title, category, city, details, target_pro_user_id) VALUES (:u, '+905550008888', 'Araç', 'Oto', 'İzmir', 'd', :p)")
    ->execute([':u' => $viewer, ':p' => $autoPros[0]]);
$jar = sys_get_temp_dir() . '/asm-test-viewer.jar';
@unlink($jar);
call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $viewer, 'test')]);
$csrf = ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')];

$p1 = page($jar, $base);
check('the first page is full and has a next cursor', count($p1['ids']) === 20 && $p1['next'] === '20');
check('the viewer\'s interest and city put an AUTO post first', in_array($p1['ids'][0], $auto, true));
$isAuto = array_map(static fn(int $id): bool => in_array($id, $auto, true), $p1['ids']);
$run = $best = 0;
foreach ($isAuto as $a) {
    $run = $a ? $run + 1 : 0;
    $best = max($best, $run);
}
check('never more than three AUTO posts in a row', $best <= 3);
check('the 10th slot goes to a cluster the viewer has shown no interest in', !in_array($p1['ids'][9], $auto, true));
check('interests were cached for the viewer', (int)$pdo->query("SELECT COUNT(*) FROM user_feed_profiles WHERE user_id = $viewer")->fetchColumn() === 1);

// --- Watching posts between pages must not reshuffle the scroll. ---
foreach (array_slice($p1['ids'], 0, 6) as $id) {
    call($jar, 'POST', "$base/api/talent_feed.php", ['action' => 'record_view', 'talentPostId' => $id], $csrf);
}
$seenRows = (int)$pdo->query("SELECT COUNT(*) FROM talent_post_views WHERE viewer_user_id = $viewer")->fetchColumn();
$hiddenLater = null;
$p2 = page($jar, $base, '&cursor=20');
check('views were recorded between the pages', $seenRows === 6);
check('page two continues without repeats', array_intersect($p1['ids'], $p2['ids']) === [] && count($p2['ids']) === $total - 20 && $p2['next'] === null);
$all = array_merge($p1['ids'], $p2['ids']);
sort($all);
$expected = array_merge($home, $auto, [$edu]);
sort($expected);
check('every post was served exactly once', $all === $expected);

// --- A new scroll starts from a fresh order: seen posts moved down. ---
$fresh = page($jar, $base);
check('a new first page demotes what was watched', array_intersect(array_slice($fresh['ids'], 0, 5), array_slice($p1['ids'], 0, 6)) === []);

// --- A post hidden after the order was built drops out of its page. ---
$victim = page($jar, $base, '&cursor=20')['ids'][0] ?? 0;
$pdo->exec("UPDATE talent_posts SET moderation_state = 'HIDDEN' WHERE id = $victim");
$after = page($jar, $base, '&cursor=20')['ids'];
check('a post hidden mid-scroll is not served', $victim > 0 && !in_array($victim, $after, true));
$pdo->exec("UPDATE talent_posts SET moderation_state = 'VISIBLE' WHERE id = $victim");

// --- Filters get their own order. ---
$onlyAuto = page($jar, $base, '&cluster=AUTO_LOGISTICS');
sort($onlyAuto['ids']);
$autoSorted = $auto;
sort($autoSorted);
check('a cluster filter returns only that cluster', $onlyAuto['ids'] === $autoSorted);
check('an invalid cursor is still rejected', call($jar, 'GET', "$base/api/talent_feed.php?scope=foryou&cursor=abc")['code'] === 400);

$cleanup();
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
