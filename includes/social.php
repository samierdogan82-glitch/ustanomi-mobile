<?php
declare(strict_types=1);

/**
 * Social layer helpers (api/social.php). The pure parts (no DB access) are
 * unit-tested in tests/php/social_test.php.
 */

const USTANOMI_COMMENT_MAX_CHARS = 500;

/** Toggle actions and the table/column they write. */
const USTANOMI_SOCIAL_TOGGLES = [
    'like'   => ['table' => 'talent_likes', 'owner' => 'user_id', 'target' => 'talent_post_id', 'counter' => 'likes_count'],
    'save'   => ['table' => 'talent_saves', 'owner' => 'user_id', 'target' => 'talent_post_id', 'counter' => null],
    'follow' => ['table' => 'pro_follows', 'owner' => 'follower_user_id', 'target' => 'pro_user_id', 'counter' => 'followers_count'],
];

/**
 * Trims, collapses runs of blank lines, strips control characters (keeps \n).
 * @throws InvalidArgumentException with a user-facing Turkish message
 */
function normalize_comment_body(string $raw): string
{
    $s = preg_replace('/[\x00-\x09\x0B-\x1F\x7F]/u', '', $raw) ?? '';
    $s = preg_replace("/\n{3,}/", "\n\n", $s) ?? '';
    $s = trim($s);
    if ($s === '') {
        throw new InvalidArgumentException('Yorum boş olamaz.');
    }
    if (mb_strlen($s) > USTANOMI_COMMENT_MAX_CHARS) {
        throw new InvalidArgumentException('Yorum en fazla ' . USTANOMI_COMMENT_MAX_CHARS . ' karakter olabilir.');
    }
    return $s;
}

const USTANOMI_POST_TITLE_MIN_CHARS       = 4;
const USTANOMI_POST_TITLE_MAX_CHARS       = 180;
const USTANOMI_POST_DESCRIPTION_MAX_CHARS = 1500;
const USTANOMI_POST_PRICE_MAX_TL          = 10_000_000;

/**
 * Validates the editable fields of a talent post (action=update_post).
 * Returns ['skill_title' => string, 'description' => string, 'starting_price_kurus' => int].
 * @throws InvalidArgumentException with a user-facing Turkish message
 */
function validate_post_update(array $payload): array
{
    $strip = static fn (string $s): string => trim(preg_replace('/[\x00-\x09\x0B-\x1F\x7F]/u', '', $s) ?? '');
    $title = $strip((string)($payload['skillTitle'] ?? ''));
    $desc  = $strip((string)($payload['description'] ?? ''));
    if (mb_strlen($title) < USTANOMI_POST_TITLE_MIN_CHARS) {
        throw new InvalidArgumentException('Başlık en az ' . USTANOMI_POST_TITLE_MIN_CHARS . ' karakter olmalıdır.');
    }
    if (mb_strlen($title) > USTANOMI_POST_TITLE_MAX_CHARS) {
        throw new InvalidArgumentException('Başlık en fazla ' . USTANOMI_POST_TITLE_MAX_CHARS . ' karakter olabilir.');
    }
    if (mb_strlen($desc) > USTANOMI_POST_DESCRIPTION_MAX_CHARS) {
        throw new InvalidArgumentException('Açıklama en fazla ' . USTANOMI_POST_DESCRIPTION_MAX_CHARS . ' karakter olabilir.');
    }
    $rawPrice = $payload['startingPriceTl'] ?? 0;
    if (!is_numeric($rawPrice)) {
        throw new InvalidArgumentException('Geçersiz başlangıç fiyatı.');
    }
    $priceTl = (float)$rawPrice;
    if (!is_finite($priceTl) || $priceTl < 0 || $priceTl > USTANOMI_POST_PRICE_MAX_TL) {
        throw new InvalidArgumentException('Geçersiz başlangıç fiyatı.');
    }
    return [
        'skill_title'          => $title,
        'description'          => $desc,
        'starting_price_kurus' => (int)round($priceTl * 100),
    ];
}

/**
 * Only the author of a still-visible post may edit or delete it. Hidden or
 * deleted posts are treated as missing so moderation cannot be undone by the owner.
 * @param array{pro_user_id: int|string, moderation_state: string}|false|null $row
 */
function post_owner_can_modify(array|false|null $row, int $uid): bool
{
    return is_array($row)
        && $uid > 0
        && (int)$row['pro_user_id'] === $uid
        && (string)$row['moderation_state'] === 'VISIBLE';
}

/** Positive int id from payload/query, or null. */
function social_id(mixed $value): ?int
{
    $id = filter_var($value, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    return $id === false ? null : (int)$id;
}

/** Handles are stored without '@', lowercase a-z0-9_. */
function normalize_handle(string $raw): ?string
{
    $h = strtolower(ltrim(trim($raw), '@'));
    return preg_match('/^[a-z0-9_]{2,64}$/', $h) === 1 ? $h : null;
}

/**
 * Parses "1,2,3" (max 50) for the batch state endpoint.
 * @return list<int>
 */
function parse_id_list(string $csv, int $max = 50): array
{
    $ids = [];
    foreach (explode(',', $csv) as $part) {
        $id = social_id(trim($part));
        if ($id !== null) {
            $ids[$id] = $id;
        }
        if (count($ids) >= $max) {
            break;
        }
    }
    return array_values($ids);
}

/**
 * SQL condition that hides rows whose author blocked the viewer or is blocked
 * by the viewer. $authorExpr is a column such as 'p.pro_user_id'; $viewerParam
 * a named placeholder the caller binds to the viewer id. The placeholder is
 * used exactly once (native prepares forbid repeats). Self blocks cannot exist,
 * so a viewer's own rows are never hidden.
 */
function blocked_filter_sql(string $authorExpr, string $viewerParam): string
{
    if (preg_match('/^[a-z_]+(\.[a-z_]+)?$/', $authorExpr) !== 1) {
        throw new InvalidArgumentException('bad author column');
    }
    if (preg_match('/^:[a-z_][a-z0-9_]*$/', $viewerParam) !== 1) {
        throw new InvalidArgumentException('bad placeholder');
    }
    return "NOT EXISTS (SELECT 1 FROM user_blocks ub
        WHERE $viewerParam IN (ub.blocker_user_id, ub.blocked_user_id)
          AND $authorExpr IN (ub.blocker_user_id, ub.blocked_user_id))";
}

/** True when either user blocked the other. */
function is_blocked_between(PDO $pdo, int $a, int $b): bool
{
    if ($a <= 0 || $b <= 0 || $a === $b) {
        return false;
    }
    $q = $pdo->prepare(
        'SELECT 1 FROM user_blocks
         WHERE (blocker_user_id = ? AND blocked_user_id = ?) OR (blocker_user_id = ? AND blocked_user_id = ?) LIMIT 1'
    );
    $q->execute([$a, $b, $b, $a]);
    return (bool)$q->fetchColumn();
}

/**
 * Blocking removes any follow relation in both directions and keeps
 * followers_count consistent. Runs inside the caller's transaction.
 */
function remove_follows_between(PDO $pdo, int $a, int $b): void
{
    $del = $pdo->prepare('DELETE FROM pro_follows WHERE follower_user_id = :f AND pro_user_id = :p');
    $dec = $pdo->prepare('UPDATE pro_social_profiles SET ' . counter_delta_sql('followers_count', false) . ' WHERE user_id = :p');
    foreach ([[$a, $b], [$b, $a]] as [$follower, $pro]) {
        $del->execute([':f' => $follower, ':p' => $pro]);
        if ($del->rowCount() === 1) {
            $dec->execute([':p' => $pro]);
        }
    }
}

/** Never below zero, even if counters drifted before this table existed. */
function counter_delta_sql(string $column, bool $increment): string
{
    if (preg_match('/^[a-z_]+$/', $column) !== 1) {
        throw new InvalidArgumentException('bad column');
    }
    return $increment ? "$column = $column + 1" : "$column = GREATEST($column, 1) - 1";
}

/** Most rows a follower / following list returns. */
const SOCIAL_FOLLOW_LIST_LIMIT = 500;

/**
 * One person in a follower / following list. $avatarUrl is resolved by the
 * caller (includes/avatar.php). Handle only for pros; customers have none.
 */
function follow_list_row(array $r, ?string $avatarUrl): array
{
    // Same escaping as e() in the bootstrap; this file stays DB/bootstrap-free.
    $esc    = static fn(string $v): string => htmlspecialchars($v, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    $handle = $r['handle'] ?? null;
    return [
        'userId'      => (int)$r['user_id'],
        'displayName' => $esc((string)$r['full_name']),
        'handle'      => $handle !== null && $handle !== '' ? '@' . $esc((string)$handle) : null,
        'avatarUrl'   => $avatarUrl,
        // Only pros can be followed; isFollowing is the viewer's own follow.
        'canFollow'   => $handle !== null && $handle !== '',
        'isFollowing' => (int)($r['i_follow'] ?? 0) === 1,
    ];
}

/**
 * Top-level comment a new reply attaches to. Replies are one level deep
 * (TikTok/Instagram): answering a reply attaches to that reply's parent.
 * Null when the parent is missing, hidden or on another post.
 */
function comment_reply_root(array|false|null $parent, int $postId): ?int
{
    if (!$parent || ($parent['moderation_state'] ?? '') !== 'VISIBLE'
        || (int)($parent['talent_post_id'] ?? 0) !== $postId) {
        return null;
    }
    return ($parent['parent_comment_id'] ?? null) !== null
        ? (int)$parent['parent_comment_id']
        : (int)$parent['id'];
}

/** Only the post's owner pins, and only a visible top-level comment. */
function can_pin_comment(array|false|null $comment, int $postOwnerId, int $uid): bool
{
    return (bool)$comment
        && $uid > 0 && $postOwnerId === $uid
        && ($comment['moderation_state'] ?? '') === 'VISIBLE'
        && ($comment['parent_comment_id'] ?? null) === null;
}

/** A comment as the app expects it ($me = viewer id, 0 for guests). */
function comment_row(array $r, int $me): array
{
    $esc    = static fn(string $v): string => htmlspecialchars($v, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    $handle = $r['handle'] ?? null;
    return [
        'id'           => (int)$r['id'],
        'parentId'     => ($r['parent_comment_id'] ?? null) !== null ? (int)$r['parent_comment_id'] : null,
        'authorName'   => $esc((string)$r['full_name']),
        'authorHandle' => $handle !== null && $handle !== '' ? '@' . $esc((string)$handle) : null,
        'body'         => $esc((string)$r['body']),
        'createdAt'    => (string)$r['created_at'],
        'mine'         => $me > 0 && (int)$r['user_id'] === $me,
        'likesCount'   => (int)($r['likes_count'] ?? 0),
        'repliesCount' => (int)($r['replies_count'] ?? 0),
        'likedByMe'    => (int)($r['liked_by_me'] ?? 0) === 1,
        'pinned'       => ($r['pinned_at'] ?? null) !== null,
    ];
}
