<?php
declare(strict_types=1);

// Run: php tests/php/feed_paging_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/feed.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// scope
check('empty scope is foryou', feed_scope('') === 'foryou');
check('foryou accepted', feed_scope('foryou') === 'foryou');
check('following accepted, case/space tolerant', feed_scope(' Following ') === 'following');
check('unknown scope rejected', feed_scope('all') === null);
check('injected scope rejected', feed_scope("following' OR 1=1") === null);

// cursor
check('empty cursor is first page', feed_cursor_offset('') === 0);
check('numeric cursor', feed_cursor_offset('40') === 40);
check('negative cursor rejected', feed_cursor_offset('-20') === null);
check('non-numeric cursor rejected', feed_cursor_offset('20; DROP TABLE x') === null);
check('float cursor rejected', feed_cursor_offset('2.5') === null);
check('cursor above max rejected', feed_cursor_offset((string)(FEED_MAX_OFFSET + 1)) === null);
check('cursor at max accepted', feed_cursor_offset((string)FEED_MAX_OFFSET) === FEED_MAX_OFFSET);

// next cursor
check('extra row means another page', feed_next_cursor(0, FEED_PAGE_SIZE + 1) === (string)FEED_PAGE_SIZE);
check('next page offset advances', feed_next_cursor(40, FEED_PAGE_SIZE + 1) === (string)(40 + FEED_PAGE_SIZE));
check('full page without extra row is last', feed_next_cursor(0, FEED_PAGE_SIZE) === null);
check('short page is last', feed_next_cursor(20, 3) === null);
check('empty page is last', feed_next_cursor(0, 0) === null);
check('never points past max offset', feed_next_cursor(FEED_MAX_OFFSET, FEED_PAGE_SIZE + 1) === null);

// order
check('foryou orders by trending', str_contains(feed_order_sql('foryou'), 'trending_score DESC'));
check('following orders newest first', str_contains(feed_order_sql('following'), 'ORDER BY created_at DESC, id DESC'));
check('both orders end with a unique tiebreak', str_ends_with(feed_order_sql('foryou'), 'id DESC') && str_ends_with(feed_order_sql('following'), 'id DESC'));

// following filter
$f = preg_replace('/\s+/', ' ', feed_following_filter_sql(':fol'));
check('following filter is EXISTS on pro_follows', str_starts_with($f, 'EXISTS (SELECT 1 FROM pro_follows pf'));
check('following filter binds the viewer once', substr_count($f, ':fol') === 1);
check('following filter matches the post author', str_contains($f, 'pf.pro_user_id = talent_posts.pro_user_id'));
$threw = false;
try {
    feed_following_filter_sql(':me OR 1=1');
} catch (InvalidArgumentException $e) {
    $threw = true;
}
check('following filter rejects bad placeholder', $threw);

exit($failures === 0 ? 0 : 1);
