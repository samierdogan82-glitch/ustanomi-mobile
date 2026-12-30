<?php
declare(strict_types=1);

// Run: php tests/php/stories_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/stories.php';
require_once __DIR__ . '/../../includes/content-report.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

putenv('PUBLIC_BASE_URL=https://cdn.example.com');
$img = str_repeat('a', 32) . '.jpg';
check('image url', story_media_url_for(7, 'PUBLIC', $img) === 'https://cdn.example.com/api/story_media.php?id=7');
check('video url', story_media_url_for(7, 'PUBLIC', str_repeat('b', 32) . '.mp4') !== null);
check('rejects php name', story_media_url_for(7, 'PUBLIC', str_repeat('a', 32) . '.php') === null);
check('rejects traversal', story_media_url_for(7, 'PUBLIC', '../x.jpg') === null);

check('caption collapses whitespace', normalize_story_caption("  Bugün \n\n pano  ") === 'Bugün pano');
check('caption capped', mb_strlen(normalize_story_caption(str_repeat('ş', 300))) === 200);

$t = new DateTimeImmutable('2026-01-10 12:00:00', new DateTimeZone('UTC'));
check('expires after 24 h', story_expires_at($t) === '2026-01-11 12:00:00');

// Grouping and ordering for the stories bar.
$row = static fn(int $pro, int $id, string $at, int $seen, string $name = 'Usta'): array => [
    'author_user_id' => $pro, 'handle' => 'usta' . $pro, 'full_name' => $name, 'is_verified_master' => 1,
    'id' => $id, 'media_type' => 'IMAGE', 'media_url' => 'u', 'duration_ms' => 5000, 'caption' => '',
    'created_at' => $at, 'expires_at' => '2099-01-01 00:00:00', 'seen' => $seen,
];
$rows = [
    $row(5, 1, '2026-01-10 08:00:00', 1),  // pro 5: all seen, older
    $row(7, 2, '2026-01-10 09:00:00', 1),  // pro 7: one seen ...
    $row(7, 3, '2026-01-10 10:00:00', 0),  // ... one unseen -> unseen group
    $row(9, 4, '2026-01-10 11:00:00', 1),  // pro 9: seen, newest
    $row(3, 5, '2026-01-10 07:00:00', 0),  // pro 3 = viewer: own, oldest
];
$g = story_groups($rows, 3);
check('four groups', count($g) === 4);
check('own group first', $g[0]['proUserId'] === 3 && $g[0]['isMe'] === true);
check('own stories count as seen', $g[0]['hasUnseen'] === false && $g[0]['stories'][0]['seen'] === true);
check('unseen group before seen ones', $g[1]['proUserId'] === 7 && $g[1]['hasUnseen'] === true);
check('seen groups newest first', $g[2]['proUserId'] === 9 && $g[3]['proUserId'] === 5);
check('stories keep chronological order', $g[1]['stories'][0]['id'] === 2 && $g[1]['stories'][1]['id'] === 3);
check('handle gets @', $g[1]['handle'] === '@usta7');
check('empty input', story_groups([], 1) === []);

// Stories are reportable.
// docs/EKSIKLER.md §1.5: feed keeps the newest 500, rate limits, retry key
// before the daily limit, audience snapshot in the story's transaction,
// escaped caption, owner-only viewers list.
$api = (string)file_get_contents(__DIR__ . '/../../api/stories.php');
check('feed keeps the newest 500 and re-orders oldest first', str_contains($api, 'ORDER BY s.created_at DESC, s.id DESC LIMIT 500') && str_contains($api, 'array_reverse($stmt->fetchAll())'));
check('view and delete are rate limited', str_contains($api, "enforce_waf_rate_limit('story_view'") && str_contains($api, "enforce_waf_rate_limit('story_delete'"));
check('retry key is honoured before the daily create limit', ($r = strpos($api, 'story_return_existing($pdo, $uid, $requestId);')) !== false && $r < (int)strpos($api, "enforce_waf_rate_limit('story_create'"));
$ins = (int)strpos($api, 'INSERT INTO pro_stories');
$snap = (int)strpos($api, 'INSERT IGNORE INTO story_audience');
$tx = (int)strrpos(substr($api, 0, $ins), '$pdo->beginTransaction();');
check('audience snapshot is inside the story transaction', $tx > 0 && $snap > $ins && $snap < (int)strpos($api, '$pdo->commit();', $ins));
check('viewers action is owner-only and newest first', str_contains($api, "\$action === 'viewers'") && str_contains($api, 'ORDER BY v.viewed_at DESC'));
check('feed carries the owner-only view count', str_contains($api, 'AS view_count'));
$inc = (string)file_get_contents(__DIR__ . '/../../includes/stories.php');
check('feed caption is escaped like the create reply', str_contains($inc, "htmlspecialchars((string)\$r['caption']"));
$g2 = story_groups([['author_user_id' => 3, 'handle' => 'me', 'full_name' => 'Ben', 'is_verified_master' => 1, 'id' => 1, 'media_type' => 'IMAGE', 'media_url' => 'u', 'duration_ms' => 5000, 'caption' => 'a <b> & c', 'created_at' => '2026-01-10 10:00:00', 'expires_at' => '2026-01-11 10:00:00', 'seen' => 0, 'view_count' => 4]], 3);
check('owner sees viewCount', $g2[0]['stories'][0]['viewCount'] === 4 && $g2[0]['stories'][0]['caption'] === 'a &lt;b&gt; &amp; c');
$g3 = story_groups([['author_user_id' => 3, 'handle' => 'me', 'full_name' => 'Ben', 'is_verified_master' => 1, 'id' => 1, 'media_type' => 'IMAGE', 'media_url' => 'u', 'duration_ms' => 5000, 'caption' => 'x', 'created_at' => '2026-01-10 10:00:00', 'expires_at' => '2026-01-11 10:00:00', 'seen' => 0, 'view_count' => 4]], 9);
check('others never see viewCount', $g3[0]['stories'][0]['viewCount'] === null);

check('STORY reportable', parse_content_report(['targetType' => 'story', 'targetId' => 4, 'reasonCode' => 'SPAM'])['target_type'] === 'STORY');

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
