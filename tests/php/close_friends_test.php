<?php
declare(strict_types=1);

// Run: php tests/php/close_friends_test.php   (exit code 1 on failure)
// The access rule runs on pdo_sqlite when available (A owner, B on the list
// when posted, C not on it).

require_once __DIR__ . '/../../includes/stories.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// Pure helpers
check('audience: empty is PUBLIC', story_audience(null) === 'PUBLIC' && story_audience('') === 'PUBLIC');
check('audience: close friends (any case)', story_audience('close_friends') === 'CLOSE_FRIENDS');
check('audience: unknown rejected', story_audience('FRIENDS') === null && story_audience(['x']) === null);
check('request id: uuid ok', story_client_request_id('3f2c1a9e-77aa-4b0e-9c1d-1e2f3a4b5c6d') !== null);
check('request id: junk rejected', story_client_request_id("x'; DROP") === null && story_client_request_id('short') === null && story_client_request_id(null) === null);
check('access sql rejects bad placeholders', (static function (): bool {
    try {
        story_access_sql('s', ':a OR 1=1', ':b');
        return false;
    } catch (InvalidArgumentException) {
        return true;
    }
})());
check('private media goes through the endpoint', str_contains((string)story_media_url_for(7, 'CLOSE_FRIENDS', str_repeat('a', 32) . '.jpg'), '/api/story_media.php?id=7'));
check('public media also checks visibility', str_contains((string)story_media_url_for(7, 'PUBLIC', str_repeat('a', 32) . '.jpg'), '/api/story_media.php?id=7'));
check('private media URL carries no file name', !str_contains((string)story_media_url_for(7, 'CLOSE_FRIENDS', str_repeat('a', 32) . '.jpg'), str_repeat('a', 32)));

// Byte ranges
check('no range: whole file', story_byte_range(null, 100) === null);
check('bytes=0-9', story_byte_range('bytes=0-9', 100) === [0, 9]);
check('bytes=90- runs to the end', story_byte_range('bytes=90-', 100) === [90, 99]);
check('bytes=-10 is the last ten', story_byte_range('bytes=-10', 100) === [90, 99]);
check('end past size is clipped', story_byte_range('bytes=50-500', 100) === [50, 99]);
check('start past size: unsatisfiable', story_byte_range('bytes=200-', 100) === false);
check('garbage header: whole file', story_byte_range('bytes=a-b', 100) === null && story_byte_range('items=0-1', 100) === null);

// Access rule on real rows
if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->exec('CREATE TABLE pro_stories (id INTEGER PRIMARY KEY, author_user_id INT, audience TEXT)');
    $pdo->exec('CREATE TABLE story_audience (story_id INT, user_id INT)');
    $pdo->exec('CREATE TABLE close_friends (owner_user_id INT, friend_user_id INT)');
    [$A, $B, $C] = [1, 2, 3];
    $sees = static function (int $viewer, int $storyId) use ($pdo): bool {
        $q = $pdo->prepare('SELECT 1 FROM pro_stories s WHERE s.id = :id AND ' . story_access_sql('s', ':o', ':m'));
        $q->execute([':id' => $storyId, ':o' => $viewer, ':m' => $viewer]);
        return (bool)$q->fetchColumn();
    };
    $post = static function (int $id, string $aud) use ($pdo, $A): void {
        $pdo->exec("INSERT INTO pro_stories VALUES ($id, $A, '$aud')");
        if ($aud === 'CLOSE_FRIENDS') {
            // Same snapshot the endpoint takes at publish time.
            $pdo->exec("INSERT INTO story_audience SELECT $id, friend_user_id FROM close_friends WHERE owner_user_id = $A");
        }
    };
    $pdo->exec("INSERT INTO close_friends VALUES ($A, $B)");
    $post(10, 'PUBLIC');
    $post(11, 'CLOSE_FRIENDS');

    check('public story: everyone sees it', $sees($A, 10) && $sees($B, 10) && $sees($C, 10) && $sees(0, 10));
    check('private story: A (owner) sees it', $sees($A, 11));
    check('private story: B (on the list) sees it', $sees($B, 11));
    check('private story: C (not on the list) does not', !$sees($C, 11));
    check('private story: guests do not', !$sees(0, 11));

    $pdo->exec("INSERT INTO close_friends VALUES ($A, $C)");
    check('C added later: still no access to the older story', !$sees($C, 11));
    $post(12, 'CLOSE_FRIENDS');
    check('C sees stories posted after being added', $sees($C, 12));

    $pdo->exec("DELETE FROM close_friends WHERE owner_user_id = $A AND friend_user_id = $B");
    check('B removed: access ends at once', !$sees($B, 11) && !$sees($B, 12));
    check('removing B does not touch C', $sees($C, 12));

    // A block deletes the list rows both ways (api/social.php) -> same as removal.
    $pdo->exec("DELETE FROM close_friends WHERE (owner_user_id = $A AND friend_user_id = $C) OR (owner_user_id = $C AND friend_user_id = $A)");
    check('blocked C loses access', !$sees($C, 12));
    check('owner keeps access throughout', $sees($A, 11) && $sees($A, 12));
} else {
    echo "SKIPPED: pdo_sqlite not loaded (access rule)\n";
}

// Endpoint wiring (read the sources)
$api = (string)file_get_contents(__DIR__ . '/../../api/stories.php');
check('feed and pro queries apply the access rule', substr_count($api, 'STORY_FEED_SQL . story_feed_access()') === 2);
check('empty list: refused with CLOSE_FRIENDS_EMPTY, not posted publicly', str_contains($api, "'errorCode' => 'CLOSE_FRIENDS_EMPTY'"));
check('audience snapshot taken at publish', str_contains($api, 'INSERT IGNORE INTO story_audience (story_id, user_id)'));
check('private media stored outside the public folder', str_contains($api, "USTANOMI_STORY_PRIVATE_DIR : 'stories'"));
check('retry key returns the existing story (also on a race)', substr_count($api, 'story_return_existing($pdo, $uid, $requestId)') === 2);
check('views, votes and answers check access', str_contains($api, "story_access_sql('s', ':acc_owner', ':acc_member')") && substr_count($api, "story_with_sticker(\$pdo, \$storyId,") === 2);
check('list: own only, blocked users hidden', str_contains($api, "WHERE cf.owner_user_id = :me AND ' . blocked_filter_sql("));
check('add: target must exist and not be blocked', str_contains($api, "is_blocked_between(\$pdo, \$uid, (int)\$target)"));
$media = (string)file_get_contents(__DIR__ . '/../../api/story_media.php');
check('media: login, access rule, block, expiry, uniform 404', str_contains($media, '$viewer <= 0') && str_contains($media, 'story_access_sql(') && str_contains($media, 'is_blocked_between(') && str_contains($media, 'expires_at > UTC_TIMESTAMP()') && substr_count($media, 'story_media_not_found()') >= 4);
$stream = (string)file_get_contents(__DIR__ . '/../../includes/media-stream.php');
check('media: never shared-cached (shared streamer)', str_contains($media, 'media_stream_file(') && str_contains($stream, "Cache-Control: private, no-store"));
$ht = (string)file_get_contents(__DIR__ . '/../../.htaccess');
check('.htaccess denies the private folder (any letter case)', str_contains($ht, 'RewriteRule ^uploads/stories_private(/|$) - [F,L,NC]'));
$soc = (string)file_get_contents(__DIR__ . '/../../api/social.php');
check('block removes close friends both ways', str_contains($soc, 'DELETE FROM close_friends WHERE (owner_user_id = :a AND friend_user_id = :b)'));

exit($failures === 0 ? 0 : 1);
