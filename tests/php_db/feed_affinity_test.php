<?php
declare(strict_types=1);
/**
 * Real DB test: a viewer's interests (includes/feed-affinity.php).
 * Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/feed_affinity_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS.
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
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
$pdo = db();
$pdo->exec("DELETE FROM users WHERE email LIKE 'aff-test-%@test.local'");
$mk = static function (string $tag, string $role = 'CUSTOMER') use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, :phone, 'x', 'Aff Test', :r)")
        ->execute([':e' => "aff-test-$tag@test.local", ':phone' => $tag === 'viewer' ? '+905550007777' : '', ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$viewer = $mk('viewer');
$idle   = $mk('idle');
$mkPro = static function (string $tag, string $cluster, string $city) use ($pdo, $mk): int {
    $id = $mk($tag, 'MASTER');
    $pdo->prepare('INSERT INTO pro_social_profiles (user_id, handle, cluster_code, profession_title, city) VALUES (:u, :h, :c, "Usta", :ci)')
        ->execute([':u' => $id, ':h' => "afftest$tag", ':c' => $cluster, ':ci' => $city]);
    return $id;
};
$home  = $mkPro('home', 'HOME_TECH', 'Ankara');
$auto  = $mkPro('auto', 'AUTO_LOGISTICS', 'İzmir');
$media = $mkPro('media', 'EVENTS_MEDIA', 'Bursa');
$post = static function (int $pro, string $cluster) use ($pdo): int {
    $pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description) VALUES (:u, '@x', :c, 'Başlık', 'd')")
        ->execute([':u' => $pro, ':c' => $cluster]);
    return (int)$pdo->lastInsertId();
};
$pHome = $post($home, 'HOME_TECH');
$pAuto = $post($auto, 'AUTO_LOGISTICS');
$pMedia = $post($media, 'EVENTS_MEDIA');

check('a user who did nothing has no interests and no city', feed_affinity_compute($pdo, $idle) === ['clusters' => [], 'city' => null]);
check('a guest gets an empty profile', feed_affinity_for_viewer($pdo, 0) === ['clusters' => [], 'city' => null]);

// --- Actions: HOME_TECH gets a like + save, AUTO a view, MEDIA an old save. ---
$pdo->prepare('INSERT INTO talent_likes (user_id, talent_post_id) VALUES (:u, :p)')->execute([':u' => $viewer, ':p' => $pHome]);
$pdo->prepare('INSERT INTO talent_saves (user_id, talent_post_id) VALUES (:u, :p)')->execute([':u' => $viewer, ':p' => $pHome]);
$pdo->prepare('INSERT INTO talent_post_views (talent_post_id, viewer_key, view_date, viewer_user_id) VALUES (:p, :k, UTC_DATE(), :u)')
    ->execute([':p' => $pAuto, ':k' => hash('sha256', 'u:' . $viewer), ':u' => $viewer]);
$pdo->prepare('INSERT INTO talent_saves (user_id, talent_post_id, created_at) VALUES (:u, :p, DATE_SUB(NOW(), INTERVAL 45 DAY))')->execute([':u' => $viewer, ':p' => $pMedia]);
$a = feed_affinity_compute($pdo, $viewer);
check('the liked and saved cluster leads at 1.0', array_key_first($a['clusters']) === 'HOME_TECH' && $a['clusters']['HOME_TECH'] === 1.0);
check('a viewed cluster is present but weaker', isset($a['clusters']['AUTO_LOGISTICS']) && $a['clusters']['AUTO_LOGISTICS'] < 0.2);
check('actions older than the window are ignored', !isset($a['clusters']['EVENTS_MEDIA']));
check('no request and no pro profile: no home city', $a['city'] === null);

// --- A direct quote request to a pro dominates and sets the home city. ---
$pdo->prepare("INSERT INTO leads (owner_customer_id, phone, service_title, category, city, details, target_pro_user_id) VALUES (:u, '+905550007777', 'Araç bakımı', 'Oto', 'İzmir', 'd', :p)")
    ->execute([':u' => $viewer, ':p' => $auto]);
$b = feed_affinity_compute($pdo, $viewer);
check('the requested pro\'s cluster now leads', array_key_first($b['clusters']) === 'AUTO_LOGISTICS');
check('home city is where the last request was', $b['city'] === 'İzmir');
$pdo->prepare("INSERT INTO leads (owner_customer_id, phone, service_title, category, city, details) VALUES (:u, '+905550007777', 'Genel iş', 'Genel', 'Ankara', 'd')")->execute([':u' => $viewer]);
$c = feed_affinity_compute($pdo, $viewer);
check('an open request with no pro or post adds no cluster but updates the city', $c['clusters'] === $b['clusters'] && $c['city'] === 'Ankara');

// --- Following counts; a pro's own posts and views of them do not. ---
$pdo->prepare('INSERT INTO pro_follows (follower_user_id, target_user_id) VALUES (:f, :p)')->execute([':f' => $idle, ':p' => $media]);
check('following a pro is an interest in their cluster', feed_affinity_compute($pdo, $idle)['clusters'] === ['EVENTS_MEDIA' => 1.0]);
$pdo->prepare('INSERT INTO talent_likes (user_id, talent_post_id) VALUES (:u, :p)')->execute([':u' => $home, ':p' => $pHome]);
$own = feed_affinity_compute($pdo, $home);
check('liking your own post is not an interest; a pro\'s home city is their profile city', $own['clusters'] === [] && $own['city'] === 'Ankara');

// --- Cache: stored, reused while fresh, rebuilt when stale. ---
$first = feed_affinity_for_viewer($pdo, $viewer);
check('first call computes and stores', $first === $c
    && (int)$pdo->query("SELECT COUNT(*) FROM user_cluster_affinity WHERE user_id = $viewer")->fetchColumn() === count($c['clusters'])
    && $pdo->query("SELECT home_city FROM user_feed_profiles WHERE user_id = $viewer")->fetchColumn() === 'Ankara');
$pdo->prepare('INSERT INTO pro_follows (follower_user_id, target_user_id) VALUES (:f, :p)')->execute([':f' => $viewer, ':p' => $media]);
check('a fresh cache is served as is', feed_affinity_for_viewer($pdo, $viewer) === $first);
$pdo->exec("UPDATE user_feed_profiles SET computed_at = DATE_SUB(NOW(), INTERVAL 40 MINUTE) WHERE user_id = $viewer");
$rebuilt = feed_affinity_for_viewer($pdo, $viewer);
check('a stale cache is rebuilt with the new follow', isset($rebuilt['clusters']['EVENTS_MEDIA'])
    && (int)$pdo->query("SELECT TIMESTAMPDIFF(SECOND, computed_at, NOW()) FROM user_feed_profiles WHERE user_id = $viewer")->fetchColumn() < 60);
$idleProfile = feed_affinity_for_viewer($pdo, $mk('fresh'));
check('a user with nothing still gets a cache row (no recompute on every request)', $idleProfile === ['clusters' => [], 'city' => null]
    && (int)$pdo->query("SELECT COUNT(*) FROM user_feed_profiles p JOIN users u ON u.id = p.user_id WHERE u.email = 'aff-test-fresh@test.local'")->fetchColumn() === 1);

// --- Removed with the account. ---
$pdo->exec("DELETE FROM leads WHERE owner_customer_id = $viewer");
$pdo->exec("DELETE FROM users WHERE id = $viewer");
check('interests are deleted with the account', (int)$pdo->query("SELECT COUNT(*) FROM user_cluster_affinity WHERE user_id = $viewer")->fetchColumn() === 0
    && (int)$pdo->query("SELECT COUNT(*) FROM user_feed_profiles WHERE user_id = $viewer")->fetchColumn() === 0);

$pdo->exec("DELETE FROM users WHERE email LIKE 'aff-test-%@test.local'");
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
