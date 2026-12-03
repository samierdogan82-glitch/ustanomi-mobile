<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: explore ordering with the quality score
 * (api/search_marketplace.php). Run it against a server started with
 * USTANOMI_FEED_RANK=1; set EXPECT_RANKED=0 to check the flag-off order.
 * Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/explore_rank_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL, EXPECT_RANKED (default 1).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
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
$ranked = getenv('EXPECT_RANKED') !== '0';
$pdo = db();
/** Titles of our test posts in the order the endpoint returns them. */
$order = static function (array $query) use ($base): array {
    $raw = @file_get_contents($base . '/api/search_marketplace.php?' . http_build_query($query + ['q' => 'EXRTEST']));
    $out = [];
    foreach ((json_decode((string)$raw, true)['results'] ?? []) as $r) {
        $out[] = substr((string)$r['skillTitle'], strlen('EXRTEST '));
    }
    return $out;
};

$pdo->exec("DELETE FROM users WHERE email LIKE 'exr-test-%@test.local'");
$mk = static function (string $tag, array $post) use ($pdo): void {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role, is_verified_master) VALUES (:e, '', 'x', 'Exr Test', 'MASTER', 1)")
        ->execute([':e' => "exr-test-$tag@test.local"]);
    $id = (int)$pdo->lastInsertId();
    $pdo->prepare('INSERT INTO pro_social_profiles (user_id, handle, profession_title, city) VALUES (:u, :h, "Usta", "İstanbul")')->execute([':u' => $id, ':h' => "exrtest_$tag"]);
    $pdo->prepare('INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description, starting_price_kurus, likes_count,
                                             trending_score, rank_score, rank_updated_at)
                   VALUES (:u, :h, "HOME_TECH", :t, "", :p, :l, :tr, :rs, NOW())')
        ->execute([':u' => $id, ':h' => "exrtest_$tag", ':t' => "EXRTEST $tag", ':p' => $post['price'], ':l' => $post['likes'],
            ':tr' => 100 + 2 * $post['likes'], ':rs' => $post['rank']]);
};
// oldhit: most likes (old order's favourite) but a low quality score.
$mk('oldhit', ['price' => 50000, 'likes' => 900, 'rank' => 20.0]);
$mk('newgood', ['price' => 50000, 'likes' => 40, 'rank' => 180.0]);
$mk('cheap', ['price' => 10000, 'likes' => 5, 'rank' => 60.0]);
$mk('unscored', ['price' => 90000, 'likes' => 300, 'rank' => 0.0]);

$default = $order([]);
check('all four test posts are found', count($default) === 4);
if ($ranked) {
    check('default order follows the quality score', $default === ['newgood', 'cheap', 'oldhit', 'unscored']);
    check('same price: the better post breaks the tie', array_slice($order(['sortBy' => 'PRICE_ASC']), 1, 2) === ['newgood', 'oldhit']);
} else {
    check('flag off: default order is the old trending order', $default === ['oldhit', 'unscored', 'newgood', 'cheap']);
    check('flag off: same price is broken by trending', array_slice($order(['sortBy' => 'PRICE_ASC']), 1, 2) === ['oldhit', 'newgood']);
}
// What the user chose is never overridden, ranked or not.
check('price ascending still starts with the cheapest', $order(['sortBy' => 'PRICE_ASC'])[0] === 'cheap');
check('price descending still starts with the dearest', $order(['sortBy' => 'PRICE_DESC'])[0] === 'unscored');
check('most liked is still by likes', $order(['sortBy' => 'MOST_LIKED']) === ['oldhit', 'unscored', 'newgood', 'cheap']);
check('a price filter still applies', $order(['maxPriceTl' => 200]) === ['cheap']);

$pdo->exec("DELETE FROM users WHERE email LIKE 'exr-test-%@test.local'");
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
