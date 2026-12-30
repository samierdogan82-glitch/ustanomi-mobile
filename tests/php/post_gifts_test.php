<?php
declare(strict_types=1);

/**
 * Post gifts (includes/post_gifts.php, api/post_gift.php): a post earns gifts
 * by level (likes or finished jobs, verified pro only); the ladder is the live
 * catalog; the split is kuruş-exact; sending stays closed without a wallet.
 *
 * Run: php tests/php/post_gifts_test.php
 */

require_once __DIR__ . '/../../includes/post_gifts.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- levels -------------------------------------------------------------------
check('no level below 100 likes / 5 jobs', post_gift_level(99, 4, true) === null);
check('bronze at 100 likes', post_gift_level(100, 0, true) === 'BRONZE');
check('bronze at 5 jobs with few likes', post_gift_level(3, 5, true) === 'BRONZE');
check('silver at 1000 likes', post_gift_level(1000, 0, true) === 'SILVER');
check('silver at 25 jobs', post_gift_level(0, 25, true) === 'SILVER');
check('gold at 10000 likes', post_gift_level(10000, 0, true) === 'GOLD');
check('gold at 100 jobs', post_gift_level(0, 100, true) === 'GOLD');
check('unverified pro never receives', post_gift_level(50000, 500, false) === null);

// --- tiers / catalog ------------------------------------------------------------
check('bronze unlocks standard only', post_gift_tiers('BRONZE') === ['STANDARD']);
check('silver adds pro', post_gift_tiers('SILVER') === ['STANDARD', 'PRO']);
check('gold unlocks all', post_gift_tiers('GOLD') === ['STANDARD', 'PRO', 'LEGEND']);
check('null level unlocks nothing', post_gift_tiers(null) === []);
$cat = post_gift_catalog('AUTO_LOGISTICS', 'SILVER');
check('catalog is the cluster ladder + universal gifts', count($cat) === 6);
$byCode = array_column($cat, null, 'code');
check('standard gift open at silver', $byCode['SPARK_PLUG']['locked'] === false && $byCode['SPARK_PLUG']['unlockedAt'] === 'BRONZE');
check('pro gift open at silver', $byCode['TWIN_TURBO']['locked'] === false && $byCode['TWIN_TURBO']['unlockedAt'] === 'SILVER');
check('legend gift locked at silver', $byCode['GOLDEN_PISTON']['locked'] === true && $byCode['GOLDEN_PISTON']['unlockedAt'] === 'GOLD');
check('catalog cheapest first', array_column($cat, 'coins') === array_values((static function (array $c): array { sort($c); return $c; })(array_column($cat, 'coins'))));
check('every cluster of the app has a ladder', count(post_gift_catalog('ARTS_CREATIVE', 'GOLD')) === 6);

// --- allowed ------------------------------------------------------------------------
check('universal gift allowed at bronze', post_gift_allowed('THANKS', 'HOME_TECH', 'BRONZE'));
check('legend gift refused at bronze', !post_gift_allowed('MASTER_TOOLBOX', 'HOME_TECH', 'BRONZE'));
check('legend gift allowed at gold', post_gift_allowed('MASTER_TOOLBOX', 'HOME_TECH', 'GOLD'));
check('other cluster gift refused', !post_gift_allowed('GOLDEN_PISTON', 'HOME_TECH', 'GOLD'));
check('nothing allowed without a level', !post_gift_allowed('THANKS', 'HOME_TECH', null));
check('unknown gift refused', !post_gift_allowed('NOPE', 'HOME_TECH', 'GOLD'));

// --- progress -----------------------------------------------------------------------
$p = post_gift_progress(40, 1, true);
check('progress below bronze names bronze next', $p['level'] === null && $p['nextLevel'] === 'BRONZE' && $p['likesToNext'] === 60 && $p['jobsToNext'] === 4);
$p = post_gift_progress(1500, 3, true);
check('silver post points at gold', $p['level'] === 'SILVER' && $p['nextLevel'] === 'GOLD' && $p['likesToNext'] === 8500 && $p['jobsToNext'] === 97);
$p = post_gift_progress(20000, 0, true);
check('gold has no next level', $p['level'] === 'GOLD' && $p['nextLevel'] === null && $p['likesToNext'] === 0);
check('unverified flagged', post_gift_progress(5000, 50, false)['verifiedRequired'] === true && post_gift_progress(5000, 50, false)['level'] === null);

// --- split (kuruş conservation) ------------------------------------------------------
foreach ([[1, 1], [5, 3], [10, 7], [333, 1], [1000, 100]] as [$coins, $qty]) {
    $s = post_gift_split($coins, $qty);
    check("split {$coins}x{$qty} conserves kuruş", $s['platformFeeKurus'] + $s['creatorNetKurus'] === $s['grossKurus']
        && $s['grossKurus'] === $coins * $qty * 50 && $s['totalCoins'] === $coins * $qty);
}
check('15% fee rounded half up (1 jeton → 50 kuruş → fee 8)', post_gift_split(1, 1)['platformFeeKurus'] === 8 && post_gift_split(1, 1)['creatorNetKurus'] === 42);
check('100 jeton → 5000 kuruş → fee 750, net 4250', post_gift_split(100, 1) === ['totalCoins' => 100, 'grossKurus' => 5000, 'platformFeeKurus' => 750, 'creatorNetKurus' => 4250]);

// --- gate + endpoint wiring --------------------------------------------------------------
check('sending stays closed without a wallet', post_gifts_sending_enabled() === false);
$api = (string)file_get_contents(__DIR__ . '/../../api/post_gift.php');
check('endpoint checks the guard before writing to the ledger',
    ($g = strpos($api, 'post_gifts_sending_enabled()')) !== false
    && $g < (int)strpos($api, 'INSERT INTO post_gift_transactions'));
check('endpoint refuses self-gifting', str_contains($api, 'Kendi paylaşımına hediye gönderemezsin.'));
check('endpoint checks the level before the ledger', ($a = strpos($api, 'post_gift_allowed(')) !== false && $a < (int)strpos($api, 'INSERT INTO post_gift_transactions'));
check('endpoint hides hidden/suspended posts', str_contains($api, 'moderation_state = "VISIBLE"') && str_contains($api, 'is_suspended'));
check('GET returns the ladder with lock flags', str_contains($api, 'post_gift_catalog('));

// A verified author above the gold threshold with a nonzero balance must
// still expose no gift keys (not even null or zero) while sending is closed.
$row = ['likes_count' => 11000, 'work_requests_count' => 105, 'total_gift_coins' => 1250];
$feedPost = ['id' => 7, ...post_gift_fields($row, true)];
$posts = [['id' => 7, 'likesCount' => 11000, 'workRequestsCount' => 105, ...post_gift_fields($row)]];
$profile = ['userId' => 9, ...profile_gift_fields($posts, true)];
foreach (['feed' => $feedPost, 'profile' => $profile, 'profile post' => $posts[0]] as $name => $payload) {
    foreach (['giftLevel', 'totalGiftCoins', 'giftCoinsTotal'] as $field) {
        check("$name omits $field when gifts are disabled", !array_key_exists($field, $payload));
    }
}
check('profile preserves job and like counts', $posts[0]['workRequestsCount'] === 105 && $posts[0]['likesCount'] === 11000);
$mig = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_23_post_gifts.sql');
check('migration adds the ledger and the post total', str_contains($mig, 'CREATE TABLE IF NOT EXISTS post_gift_transactions') && str_contains($mig, 'ADD COLUMN total_gift_coins'));
$schema = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
check('schema has the ledger and the post total', str_contains($schema, 'CREATE TABLE IF NOT EXISTS post_gift_transactions') && str_contains($schema, 'total_gift_coins BIGINT UNSIGNED NOT NULL DEFAULT 0 AFTER') === false && substr_count($schema, 'total_gift_coins BIGINT UNSIGNED NOT NULL DEFAULT 0') >= 2);

// The app mirrors the thresholds (flutter_app/lib/features/gifts/post_gifts.dart):
// enum entries read  bronze('BRONZE', 'Bronz', 100, 5, ...).
$dart = (string)file_get_contents(__DIR__ . '/../../flutter_app/lib/features/gifts/post_gifts.dart');
foreach (POST_GIFT_LEVELS as $code => $rule) {
    $q  = chr(39); // single quote, kept out of the pattern literal
    $re = '/' . $q . $code . $q . ',\s*' . $q . '[^' . $q . ']+' . $q . ',\s*' . $rule['likes'] . ',\s*' . $rule['jobs'] . '(?!\d)/';
    check("app knows $code thresholds", preg_match($re, $dart) === 1);
}
check('app gates sending behind USTANOMI_GIFTS on a real server', str_contains($dart, "bool.fromEnvironment('USTANOMI_GIFTS')"));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
