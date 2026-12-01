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
    $pdo->exec("INSERT INTO pro_social_profiles VALUES (5, 'mesalegold')");
    check('pro posts as their own handle', author_handle($pdo, 5) === 'mesalegold');
    check('no profile: neutral uzman_<id>', author_handle($pdo, 9) === 'uzman_9');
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
