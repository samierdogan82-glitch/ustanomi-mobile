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
check('toggles are like/save/repost/follow', array_keys(USTANOMI_SOCIAL_TOGGLES) === ['like', 'save', 'repost', 'follow']);
check('save has no counter', USTANOMI_SOCIAL_TOGGLES['save']['counter'] === null);
check('repost increments reposts_count on talent_reposts',
    USTANOMI_SOCIAL_TOGGLES['repost']['table'] === 'talent_reposts'
    && USTANOMI_SOCIAL_TOGGLES['repost']['counter'] === 'reposts_count');

// Own posts: edit validation.
function post_update_error(array $payload): ?string
{
    try {
        validate_post_update($payload);
        return null;
    } catch (InvalidArgumentException $e) {
        return $e->getMessage();
    }
}

$upd = validate_post_update(['skillTitle' => '  Kombi bakımı ', 'description' => "Hızlı\x07 servis", 'startingPriceTl' => '249.90']);
check('post update trims and strips control chars', $upd['skill_title'] === 'Kombi bakımı' && $upd['description'] === 'Hızlı servis');
check('post update price in kuruş', $upd['starting_price_kurus'] === 24990);
check('post update price defaults to zero', validate_post_update(['skillTitle' => 'Boya'])['starting_price_kurus'] === 0);
check('post update rejects short title', post_update_error(['skillTitle' => 'Ab']) !== null);
check('post update rejects 181-char title', post_update_error(['skillTitle' => str_repeat('ş', 181)]) !== null);
check('post update accepts 1500-char description', post_update_error(['skillTitle' => 'Tesisat', 'description' => str_repeat('ş', 1500)]) === null);
check('post update rejects 1501-char description', post_update_error(['skillTitle' => 'Tesisat', 'description' => str_repeat('ş', 1501)]) !== null);
check('post update rejects negative price', post_update_error(['skillTitle' => 'Tesisat', 'startingPriceTl' => -1]) !== null);
check('post update rejects non-numeric price', post_update_error(['skillTitle' => 'Tesisat', 'startingPriceTl' => '12abc']) !== null);
check('post update rejects absurd price', post_update_error(['skillTitle' => 'Tesisat', 'startingPriceTl' => 10_000_001]) !== null);

// Own posts: only the author of a visible post may edit or delete it.
check('owner of visible post may modify', post_owner_can_modify(['author_user_id' => '7', 'moderation_state' => 'VISIBLE'], 7));
check('other user may not modify', !post_owner_can_modify(['author_user_id' => 7, 'moderation_state' => 'VISIBLE'], 8));
check('hidden post is not editable by owner', !post_owner_can_modify(['author_user_id' => 7, 'moderation_state' => 'HIDDEN'], 7));
check('deleted post is not editable again', !post_owner_can_modify(['author_user_id' => 7, 'moderation_state' => 'DELETED'], 7));
check('missing post is not editable', !post_owner_can_modify(false, 7) && !post_owner_can_modify(null, 7));
check('anonymous may not modify', !post_owner_can_modify(['author_user_id' => 0, 'moderation_state' => 'VISIBLE'], 0));

// Comments can now be reported.
$r = parse_content_report(['targetType' => 'comment', 'targetId' => 9, 'reasonCode' => 'ABUSE']);
check('comment reports accepted', $r['target_type'] === 'COMMENT');

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
