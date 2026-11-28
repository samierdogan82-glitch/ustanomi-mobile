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
check('image url', story_media_url($img) === 'https://cdn.example.com/uploads/stories/' . $img);
check('video url', story_media_url(str_repeat('b', 32) . '.mp4') !== null);
check('rejects php name', story_media_url(str_repeat('a', 32) . '.php') === null);
check('rejects traversal', story_media_url('../x.jpg') === null);

check('caption collapses whitespace', normalize_story_caption("  Bugün \n\n pano  ") === 'Bugün pano');
check('caption capped', mb_strlen(normalize_story_caption(str_repeat('ş', 300))) === 200);

$t = new DateTimeImmutable('2026-01-10 12:00:00', new DateTimeZone('UTC'));
check('expires after 24 h', story_expires_at($t) === '2026-01-11 12:00:00');

// Grouping and ordering for the stories bar.
$row = static fn(int $pro, int $id, string $at, int $seen, string $name = 'Usta'): array => [
    'pro_user_id' => $pro, 'handle' => 'usta' . $pro, 'full_name' => $name, 'is_verified_master' => 1,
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
check('STORY reportable', parse_content_report(['targetType' => 'story', 'targetId' => 4, 'reasonCode' => 'SPAM'])['target_type'] === 'STORY');

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
