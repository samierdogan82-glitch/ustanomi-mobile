<?php
declare(strict_types=1);

// Run: php tests/php/follow_lists_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/social.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// follow_list_row
$pro = follow_list_row(['user_id' => '12', 'full_name' => 'Ali Usta', 'handle' => 'ali_usta', 'i_follow' => '1'], 'https://cdn/a.jpg');
check('pro row: id is int', $pro['userId'] === 12);
check('pro row: handle gets @', $pro['handle'] === '@ali_usta');
check('pro row: can be followed', $pro['canFollow'] === true);
check('pro row: follow state', $pro['isFollowing'] === true);
check('pro row: avatar passed through', $pro['avatarUrl'] === 'https://cdn/a.jpg');

$cust = follow_list_row(['user_id' => 5, 'full_name' => 'Ayşe', 'handle' => null, 'i_follow' => 0], null);
check('customer row: no handle', $cust['handle'] === null);
check('customer row: cannot be followed', $cust['canFollow'] === false);
check('customer row: not following', $cust['isFollowing'] === false);
check('customer row: no avatar', $cust['avatarUrl'] === null);

$xss = follow_list_row(['user_id' => 1, 'full_name' => '<script>x</script>', 'handle' => 'a"b'], null);
check('name is HTML-escaped', $xss['displayName'] === '&lt;script&gt;x&lt;/script&gt;');
check('handle is HTML-escaped', $xss['handle'] === '@a&quot;b');
check('empty handle counts as none', follow_list_row(['user_id' => 1, 'full_name' => 'x', 'handle' => ''], null)['canFollow'] === false);

// Endpoint wiring (no DB here: read the source)
$src  = (string)file_get_contents(__DIR__ . '/../../api/social.php');
$auth = (int)strpos($src, 'Remaining GET actions need a signed-in user');
$list = (int)strpos($src, "\$action === 'followers' || \$action === 'following'");
$body = substr($src, $list, 1600);
check('lists exist', $list > 0);
check('lists come after the auth gate', $auth > 0 && $list > $auth);
check('lists are the caller\'s own (bound to the session user)', str_contains($body, "':me' => \$user['id']"));
check('lists take no handle / user id from the request', !str_contains($body, '$_GET'));
check('suspended and deleted users are hidden', str_contains($body, 'u.is_suspended = 0') && str_contains($body, 'u.is_active = 1'));
check('lists are capped', str_contains($body, 'SOCIAL_FOLLOW_LIST_LIMIT'));
check('state returns followed authors', str_contains($src, "'following' => array_map('intval'"));

exit($failures === 0 ? 0 : 1);
