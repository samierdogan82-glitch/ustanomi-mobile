<?php
declare(strict_types=1);

// Run: php tests/php/social_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/social.php';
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

function comment_error(string $raw): ?string
{
    try {
        normalize_comment_body($raw);
        return null;
    } catch (InvalidArgumentException $e) {
        return $e->getMessage();
    }
}

// Comments.
check('trims comment', normalize_comment_body("  Harika iş!  ") === 'Harika iş!');
check('strips control chars, keeps newline', normalize_comment_body("a\x07b\nc") === "ab\nc");
check('collapses blank lines', normalize_comment_body("a\n\n\n\nb") === "a\n\nb");
check('rejects empty', comment_error("   \n ") !== null);
check('rejects too long', comment_error(str_repeat('ş', 501)) !== null);
check('accepts 500 multibyte chars', comment_error(str_repeat('ş', 500)) === null);

// Ids and handles.
check('id from string', social_id('42') === 42);
check('id rejects zero/negative/sql', social_id('0') === null && social_id('-3') === null && social_id('1 OR 1=1') === null);
check('handle strips @ and lowercases', normalize_handle('@Ali_Tesisat') === 'ali_tesisat');
check('handle rejects path', normalize_handle('../admin') === null);
check('id list dedupes and caps', parse_id_list('3,3,abc,5,0,7', 2) === [3, 5]);

// Counters never go negative and only accept plain column names.
check('increment sql', counter_delta_sql('likes_count', true) === 'likes_count = likes_count + 1');
check('decrement floors at zero', counter_delta_sql('likes_count', false) === 'likes_count = GREATEST(likes_count, 1) - 1');
try {
    counter_delta_sql('likes_count; DROP TABLE users', true);
    check('rejects injected column', false);
} catch (InvalidArgumentException) {
    check('rejects injected column', true);
}

// Toggle map only names known tables.
check('toggles are like/save/follow', array_keys(USTANOMI_SOCIAL_TOGGLES) === ['like', 'save', 'follow']);
check('save has no counter', USTANOMI_SOCIAL_TOGGLES['save']['counter'] === null);

// Comments can now be reported.
$r = parse_content_report(['targetType' => 'comment', 'targetId' => 9, 'reasonCode' => 'ABUSE']);
check('comment reports accepted', $r['target_type'] === 'COMMENT');

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
