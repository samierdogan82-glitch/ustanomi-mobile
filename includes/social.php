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
