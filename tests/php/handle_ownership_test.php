<?php
declare(strict_types=1);

// K4/K5: posts and profiles carry the author's own handle; never a client one.
// php tests/php/handle_ownership_test.php

require_once __DIR__ . '/../../includes/social.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}

if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
    $pdo->exec('CREATE TABLE pro_social_profiles (user_id INTEGER PRIMARY KEY, handle TEXT UNIQUE)');
    $pdo->exec('CREATE TABLE users (id INTEGER PRIMARY KEY, handle TEXT UNIQUE, city TEXT)');
    $pdo->exec('CREATE TABLE talent_posts (id INTEGER PRIMARY KEY, author_user_id INT, pro_handle TEXT)');
    $pdo->exec("INSERT INTO pro_social_profiles VALUES (5, 'mesalegold')");
    $pdo->exec("INSERT INTO users VALUES (5, NULL, NULL), (9, NULL, NULL), (10, 'kullanici_11', NULL), (11, NULL, NULL)");
    $pdo->exec("INSERT INTO talent_posts VALUES (1, 9, 'uzman_9')");
    check('pro posts as their own handle', author_handle($pdo, 5) === 'mesalegold');
    check('pro handle copied to the account', $pdo->query('SELECT handle FROM users WHERE id = 5')->fetchColumn() === 'mesalegold');
    check('no profile: the account gets kullanici_<id>', author_handle($pdo, 9) === 'kullanici_9' && author_handle($pdo, 9) === 'kullanici_9');
    check('older posts are renamed', $pdo->query('SELECT pro_handle FROM talent_posts WHERE id = 1')->fetchColumn() === 'kullanici_9');
    check('a taken default gets a suffix', preg_match('/^kullanici_11_[0-9a-f]{4}$/', author_handle($pdo, 11)) === 1);
    check("another account's handle is taken", user_handle_taken($pdo, 'mesalegold', 9) && !user_handle_taken($pdo, 'mesalegold', 5));
} else {
    echo "SKIPPED: pdo_sqlite\n";
}

$root = __DIR__ . '/../..';
foreach (['api/talent_feed.php', 'api/talent_video_upload.php', 'api/talent_photo_upload.php'] as $f) {
    $src = (string)file_get_contents("$root/$f");
    check("$f: handle from author_handle()", str_contains($src, 'author_handle(db(), (int)$user[\'id\'])'));
    check("$f: no client/pro_handle handle", !str_contains($src, "\$payload['proHandle']") && !str_contains($src, "\$user['pro_handle']"));
}
$feed = (string)file_get_contents("$root/api/talent_feed.php");
check('share_talent: no fake like/trending, rate limited', str_contains($feed, ':price, 0, 0, 0, NOW()') && str_contains($feed, "enforce_waf_rate_limit('share_talent'"));
$show = (string)file_get_contents("$root/api/pro_showcase.php");
check('showcase: no upsert on the unique handle', !str_contains($show, 'ON DUPLICATE KEY UPDATE'));
check('showcase: existing profile updated by user_id only', str_contains($show, 'price_menu_json = :prices, updated_at = NOW() WHERE user_id = :uid'));
check('showcase: taken handle refused', substr_count($show, "'Bu kullanıcı adı alınmış.'], 409") === 2);

exit($failures === 0 ? 0 : 1);
