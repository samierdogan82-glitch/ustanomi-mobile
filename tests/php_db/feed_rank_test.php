<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: "Senin için" quality ranking (includes/feed-rank.php,
 * api/talent_feed.php with USTANOMI_FEED_RANK=1 on the test server).
 * Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/feed_rank_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/feed-rank.php';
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
$feed = static function () use ($base): array {
    $raw = @file_get_contents("$base/api/talent_feed.php?scope=foryou");
    $ids = [];
    foreach ((json_decode((string)$raw, true)['talents'] ?? []) as $t) {
        $ids[] = (int)$t['id'];
    }
    return $ids;
};

$cleanup = static function () use ($pdo): void {
    $pdo->exec("DELETE r FROM moderation_reports r JOIN users u ON u.id = r.reporter_user_id WHERE u.email LIKE 'rank-test-%@test.local'");
    $pdo->exec('DELETE FROM talent_posts');
    $pdo->exec("DELETE FROM users WHERE email LIKE 'rank-test-%@test.local'");
};
$cleanup();
$mk = static function (string $tag, int $verified = 0) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role, is_verified_master) VALUES (:e, '5550006666', 'x', 'Rank Test', 'MASTER', :v)")
        ->execute([':e' => "rank-test-$tag@test.local", ':v' => $verified]);
    return (int)$pdo->lastInsertId();
};
$pro = $mk('pro');
$viewer = $mk('viewer');
$post = static function (string $title, array $c, int $ageHours, string $state = 'VISIBLE') use ($pdo, $pro): int {
    $pdo->prepare(
        "INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description, video_filename, likes_count, comments_count,
                                   views_count, work_requests_count, trending_score, moderation_state, created_at)
         VALUES (:u, '@ranktestusta', :t, 'd', :f, :l, :c, :v, :r, :tr, :m, DATE_SUB(NOW(), INTERVAL :h HOUR))"
    )->execute([':u' => $pro, ':t' => $title, ':f' => md5($title) . '.mp4', ':l' => $c['likes'] ?? 0, ':c' => $c['comments'] ?? 0,
        ':v' => $c['views'] ?? 0, ':r' => $c['requests'] ?? 0, ':tr' => 100 + 2 * ($c['likes'] ?? 0), ':m' => $state, ':h' => $ageHours]);
    return (int)$pdo->lastInsertId();
};
// The old order would be: oldHit (most likes), then newGood, then the rest.
$oldHit  = $post('Aylar önceki hit', ['likes' => 900, 'comments' => 40, 'requests' => 4, 'views' => 30000], 24 * 120);
$newGood = $post('Yeni ve iş getiren', ['likes' => 40, 'comments' => 8, 'requests' => 3, 'views' => 500], 20);
$dead    = $post('Eski, ilgi görmemiş', ['views' => 5000], 24 * 90);
$fresh   = $post('Az önce yüklendi', ['views' => 3], 1);
$hidden  = $post('Gizlenmiş', ['likes' => 5000, 'views' => 6000], 2, 'HIDDEN');
$pdo->prepare('INSERT INTO talent_saves (user_id, talent_post_id) VALUES (:u, :p)')->execute([':u' => $viewer, ':p' => $newGood]);

// --- Lazy refresh: nothing is scored yet; the first feed request scores. ---
check('posts start unscored', (int)$pdo->query('SELECT COUNT(*) FROM talent_posts WHERE rank_updated_at IS NOT NULL')->fetchColumn() === 0);
$ids = $feed();
check('the feed request scored the visible posts', (int)$pdo->query('SELECT COUNT(*) FROM talent_posts WHERE rank_updated_at IS NOT NULL')->fetchColumn() === 4);
check('hidden posts are neither scored nor shown', !in_array($hidden, $ids, true)
    && $pdo->query("SELECT rank_updated_at FROM talent_posts WHERE id = $hidden")->fetchColumn() === null);
check('the converting new post leads, the months-old hit no longer does', ($ids[0] ?? 0) === $newGood && array_search($oldHit, $ids, true) > 0);
check('the dead old post is last', end($ids) === $dead);
check('a brand-new post is ahead of the dead one', array_search($fresh, $ids, true) < array_search($dead, $ids, true));
$scoreOf = static fn(int $id): float => (float)$pdo->query("SELECT rank_score FROM talent_posts WHERE id = $id")->fetchColumn();
check('the save was counted', abs($scoreOf($newGood) - feed_rank_score(['likes' => 40, 'comments' => 8, 'saves' => 1, 'requests' => 3, 'views' => 500, 'age_seconds' => 20 * 3600])) < 1.0);

// --- Fresh scores are left alone; the lock keeps a second worker out. ---
$stamp = $pdo->query("SELECT rank_updated_at FROM talent_posts WHERE id = $newGood")->fetchColumn();
check('fresh scores are not recomputed', feed_rank_refresh_if_stale($pdo) === false);
$pdo->exec("UPDATE talent_posts SET rank_updated_at = DATE_SUB(NOW(), INTERVAL 20 MINUTE)");
$other = new PDO(sprintf('mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4', getenv('DB_HOST'), getenv('DB_PORT') ?: '3306', getenv('DB_NAME')), getenv('DB_USER') ?: 'root', getenv('DB_PASS') ?: '');
$other->query('SELECT GET_LOCK("ustanomi_feed_rank", 0)');
check('stale but locked by another worker: skipped', feed_rank_refresh_if_stale($pdo) === false);
$other->query('SELECT RELEASE_LOCK("ustanomi_feed_rank")');
check('stale and free: recomputed', feed_rank_refresh_if_stale($pdo) === true
    && (int)$pdo->query('SELECT COUNT(*) FROM talent_posts WHERE rank_updated_at > DATE_SUB(NOW(), INTERVAL 1 MINUTE)')->fetchColumn() === 4);

// --- Reports push a post down; a new post is scored on the next request. ---
$before = $scoreOf($newGood);
$pdo->prepare("INSERT INTO moderation_reports (reporter_user_id, target_type, target_id, reason_code) VALUES (:u, 'TALENT_POST', :p, 'SPAM')")->execute([':u' => $viewer, ':p' => $newGood]);
feed_rank_recompute($pdo);
check('an open report lowers the score', $scoreOf($newGood) < $before * 0.7);
$late = $post('Sonradan eklendi', ['views' => 1], 0);
$ids2 = $feed();
check('a post added later is scored by the next feed request', in_array($late, $ids2, true) && $scoreOf($late) > 0);

// --- Dry run stores nothing. ---
$pdo->exec('UPDATE talent_posts SET rank_score = 0, rank_updated_at = NULL');
$dry = feed_rank_recompute($pdo, 2000, false);
check('dry run returns scores and stores nothing', is_array($dry) && count($dry) === 5
    && (int)$pdo->query('SELECT COUNT(*) FROM talent_posts WHERE rank_updated_at IS NOT NULL')->fetchColumn() === 0);

$cleanup();
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
