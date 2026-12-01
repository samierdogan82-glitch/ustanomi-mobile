<?php
declare(strict_types=1);

// Run: php tests/php/user_blocks_test.php   (exit code 1 on failure)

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

function filter_error(string $author, string $param): ?string
{
    try {
        blocked_filter_sql($author, $param);
        return null;
    } catch (InvalidArgumentException $e) {
        return $e->getMessage();
    }
}

$sql = blocked_filter_sql('p.pro_user_id', ':me');
$flat = preg_replace('/\s+/', ' ', $sql);

check('filter is a NOT EXISTS on user_blocks', str_starts_with($flat, 'NOT EXISTS (SELECT 1 FROM user_blocks ub'));
check('filter names the author column', str_contains($flat, 'p.pro_user_id IN (ub.blocker_user_id, ub.blocked_user_id)'));
check('filter names the viewer placeholder', str_contains($flat, ':me IN (ub.blocker_user_id, ub.blocked_user_id)'));
// Native prepares (ATTR_EMULATE_PREPARES=false) reject a repeated named placeholder.
check('placeholder appears exactly once', substr_count($sql, ':me') === 1);
check('both directions are covered', substr_count($flat, 'ub.blocker_user_id') === 2 && substr_count($flat, 'ub.blocked_user_id') === 2);
check('unaliased column accepted', filter_error('pro_user_id', ':viewer_id') === null);
check('rejects injected author column', filter_error('pro_user_id; DROP TABLE users', ':me') !== null);
check('rejects placeholder without colon', filter_error('p.pro_user_id', 'me') !== null);
check('rejects placeholder with spaces', filter_error('p.pro_user_id', ':me OR 1=1') !== null);

// Two filters on one query need two distinct placeholders.
$inbox = blocked_filter_sql('m.sender_user_id', ':b1') . ' AND ' . blocked_filter_sql('m.recipient_user_id', ':b2');
check('distinct placeholders compose', substr_count($inbox, ':b1') === 1 && substr_count($inbox, ':b2') === 1);

check('helpers exist', function_exists('is_blocked_between') && function_exists('remove_follows_between'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
