<?php
declare(strict_types=1);

// Run: php tests/php/comment_threads_test.php   (exit code 1 on failure)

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

// comment_reply_root: one level deep
$top   = ['id' => 10, 'talent_post_id' => 5, 'parent_comment_id' => null, 'moderation_state' => 'VISIBLE'];
$reply = ['id' => 11, 'talent_post_id' => 5, 'parent_comment_id' => 10, 'moderation_state' => 'VISIBLE'];
check('reply to a top-level comment attaches to it', comment_reply_root($top, 5) === 10);
check('reply to a reply attaches to the top-level comment', comment_reply_root($reply, 5) === 10);
check('parent on another post is rejected', comment_reply_root($top, 6) === null);
check('deleted parent is rejected', comment_reply_root(['moderation_state' => 'DELETED'] + $top, 5) === null);
check('hidden parent is rejected', comment_reply_root(['moderation_state' => 'HIDDEN'] + $top, 5) === null);
check('missing parent is rejected', comment_reply_root(false, 5) === null && comment_reply_root(null, 5) === null);

// can_pin_comment
check('post owner pins a top-level comment', can_pin_comment($top, 7, 7));
check('someone else cannot pin', !can_pin_comment($top, 7, 8));
check('guest cannot pin', !can_pin_comment($top, 0, 0));
check('a reply cannot be pinned', !can_pin_comment($reply, 7, 7));
check('a deleted comment cannot be pinned', !can_pin_comment(['moderation_state' => 'DELETED'] + $top, 7, 7));
check('missing comment cannot be pinned', !can_pin_comment(false, 7, 7));

// comment_row
$row = comment_row([
    'id' => '3', 'user_id' => '9', 'parent_comment_id' => '1', 'full_name' => '<b>Ali</b>', 'handle' => 'ali',
    'body' => 'a & b', 'created_at' => '2026-12-01 10:00:00', 'pinned_at' => '2026-12-01 11:00:00',
    'likes_count' => '4', 'replies_count' => '2', 'liked_by_me' => '1',
], 9);
check('row: ids are ints', $row['id'] === 3 && $row['parentId'] === 1);
check('row: name and body escaped', $row['authorName'] === '&lt;b&gt;Ali&lt;/b&gt;' && $row['body'] === 'a &amp; b');
check('row: handle gets @', $row['authorHandle'] === '@ali');
check('row: counts and flags', $row['likesCount'] === 4 && $row['repliesCount'] === 2 && $row['likedByMe'] && $row['pinned'] && $row['mine']);
$guest = comment_row(['id' => 1, 'user_id' => 9, 'full_name' => 'x', 'body' => 'y', 'created_at' => ''], 0);
check('row: guest never owns, defaults are zero', !$guest['mine'] && $guest['likesCount'] === 0 && !$guest['pinned'] && $guest['parentId'] === null && !$guest['likedByMe']);

// Endpoint wiring (no DB here: read the source)
check('comment rows carry the author id (block from the comment)', comment_row(['id' => 1, 'user_id' => 42, 'full_name' => 'A', 'body' => 'b', 'created_at' => '2026-01-01 00:00:00'], 7)['authorUserId'] === 42);
$src = (string)file_get_contents(__DIR__ . '/../../api/social.php');
$seg = static function (string $from) use ($src): string {
    $i = strpos($src, $from);
    return $i === false ? '' : substr($src, $i, 2200);
};
$list = $seg("\$action === 'comments'");
check('comment list is top-level only', str_contains($list, 'c.parent_comment_id IS NULL'));
check('pinned comment comes first', str_contains($list, 'ORDER BY (c.pinned_at IS NULL), c.pinned_at DESC'));
check('viewer placeholder appears once in the column list', substr_count((string)preg_replace('/.*const SOCIAL_COMMENT_COLUMNS = \'(.*?)\';.*/s', '$1', $src), ':viewer') === 1);
$replies = $seg("\$action === 'comment_replies'");
check('replies need a visible parent and post', str_contains($replies, 'pc.moderation_state = "VISIBLE"') && str_contains($replies, 'tp.moderation_state = "VISIBLE"'));
check('replies hide blocked users', str_contains($replies, 'blocked_filter_sql'));
$like = $seg("\$action === 'like_comment'");
check('comment like is rate limited and idempotent', str_contains($like, 'enforce_waf_rate_limit') && str_contains($like, 'INSERT IGNORE INTO talent_comment_likes'));
check('comment like respects blocks', str_contains($like, 'is_blocked_between'));
$pin = $seg("\$action === 'pin_comment'");
check('pin checks ownership with a uniform 404', str_contains($pin, 'can_pin_comment') && str_contains($pin, "'Yorum bulunamadı.'], 404"));
check('one pinned comment per post', str_contains($pin, 'SET pinned_at = NULL WHERE talent_post_id = :p'));
$del = $seg("\$action === 'delete_comment'");
check('deleting a top-level comment removes its replies', str_contains($del, 'WHERE parent_comment_id = :id AND moderation_state = "VISIBLE"'));
check('comments_count drops by every removed comment', str_contains($del, 'GREATEST(comments_count, :n) - :n2'));
$post = $seg("\$action === 'comment')");
check('reply root goes through comment_reply_root', str_contains($post, 'comment_reply_root($parent, $postId)'));

exit($failures === 0 ? 0 : 1);
