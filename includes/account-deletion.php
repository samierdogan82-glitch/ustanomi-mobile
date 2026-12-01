<?php
declare(strict_types=1);

/**
 * Account deletion (api/delete_account.php). KVKK Art. 7 / App Store 5.1.1(v).
 *
 * The user's own content disappears (posts, stories, comments marked DELETED;
 * likes, saves, follows, push tokens and the pro profile removed), their DM
 * bodies are blanked, and the users row is anonymised but kept: escrow and
 * ledger rows reference it and must survive for the legal retention period.
 *
 * Pure functions only, so tests/php/account_deletion_test.php can assert the
 * statement list (tables, order, anonymisation values) without a database.
 */

/** Display name of a deleted account everywhere it is still referenced. */
const USTANOMI_DELETED_USER_NAME = 'Silinmiş Kullanıcı';

/** Placeholder e-mail: unique per user, never deliverable. */
function deleted_user_email(int $userId, string $nonce): string
{
    if (preg_match('/^[a-f0-9]{8}$/', $nonce) !== 1) {
        throw new InvalidArgumentException('nonce must be 8 hex chars');
    }
    return 'deleted_' . $userId . '_' . $nonce . '@anon.ustanomi.local';
}

/**
 * Placeholder phone: unique per user, fits VARCHAR(20) and never matches a
 * real number, so phone sign-in cannot land on the dead row.
 */
function deleted_user_phone(int $userId): string
{
    return 'del_' . $userId;
}

/**
 * Ordered cleanup statements. Every item is [sql, params]; counters are
 * fixed before the rows they count are removed. Runs inside the caller's
 * transaction after the active-escrow check.
 *
 * @return list<array{0: string, 1: array<string, int|string>}>
 */
function account_deletion_statements(int $userId, string $anonEmail, string $anonPhone): array
{
    if ($userId <= 0) {
        throw new InvalidArgumentException('bad user id');
    }
    $u = [':uid' => $userId];
    return [
        // Own content: hidden from every reader (they filter on VISIBLE), files
        // kept for the purge job via deleted_at.
        ['UPDATE talent_posts SET moderation_state = "DELETED", deleted_at = COALESCE(deleted_at, UTC_TIMESTAMP())
          WHERE pro_user_id = :uid', $u],
        ['UPDATE pro_stories SET moderation_state = "DELETED" WHERE pro_user_id = :uid', $u],
        // Comments on other people's posts: counter first, then the rows.
        ['UPDATE talent_posts p
          JOIN (SELECT talent_post_id, COUNT(*) AS c FROM talent_comments
                WHERE user_id = :uid AND moderation_state = "VISIBLE" GROUP BY talent_post_id) x
            ON x.talent_post_id = p.id
          SET p.comments_count = GREATEST(p.comments_count, x.c) - x.c', $u],
        ['UPDATE talent_comments SET moderation_state = "DELETED" WHERE user_id = :uid', $u],
        // Follows in both directions; the pros this user followed lose one follower.
        ['UPDATE pro_social_profiles sp JOIN pro_follows f ON f.pro_user_id = sp.user_id
          SET sp.followers_count = GREATEST(sp.followers_count, 1) - 1
          WHERE f.follower_user_id = :uid', $u],
        ['DELETE FROM pro_follows WHERE follower_user_id = :uid OR pro_user_id = :uid2', [':uid' => $userId, ':uid2' => $userId]],
        // Likes and saves.
        ['UPDATE talent_posts p JOIN talent_likes l ON l.talent_post_id = p.id
          SET p.likes_count = GREATEST(p.likes_count, 1) - 1
          WHERE l.user_id = :uid', $u],
        ['DELETE FROM talent_likes WHERE user_id = :uid', $u],
        ['DELETE FROM talent_saves WHERE user_id = :uid', $u],
        ['DELETE FROM talent_comment_likes WHERE user_id = :uid', $u],
        // Watch history (KVKK); the posts' views_count totals stay.
        ['DELETE FROM talent_post_views WHERE viewer_user_id = :uid', $u],
        // Devices and the public pro profile (handle is freed).
        ['DELETE FROM device_push_tokens WHERE user_id = :uid', $u],
        ['DELETE FROM pro_social_profiles WHERE user_id = :uid', $u],
        // DMs: rows stay (the other party keeps the thread), own words go.
        ['UPDATE dm_messages SET message_body = "", media_filename = NULL WHERE sender_user_id = :uid', $u],
        ['DELETE FROM dm_message_reactions WHERE user_id = :uid', $u],
        ['DELETE FROM dm_thread_states WHERE user_id = :uid', $u],
        ['DELETE FROM story_poll_votes WHERE user_id = :uid', $u],
        ['DELETE FROM story_question_answers WHERE user_id = :uid', $u],
        ['DELETE FROM close_friends WHERE owner_user_id = :uid OR friend_user_id = :uid2', [':uid' => $userId, ':uid2' => $userId]],
        ['DELETE FROM story_audience WHERE user_id = :uid', $u],
        ['DELETE FROM story_highlights WHERE owner_user_id = :uid', $u],
        ['DELETE FROM business_profiles WHERE user_id = :uid', $u],
        // Identity documents.
        ['DELETE FROM user_kyc_identities WHERE user_id = :uid', $u],
        // Apple/Google sign-in links: a leftover row would log the person
        // back into this anonymised account.
        ['DELETE FROM user_identities WHERE user_id = :uid', $u],
        // The account itself: anonymised, deactivated, stamped. Escrow and
        // ledger rows keep pointing at this id.
        ['UPDATE users
          SET email = :email, phone = :phone, full_name = :name, password_hash = "", bio = NULL, avatar_path = NULL, notif_muted = NULL,
              is_active = 0, deleted_at = UTC_TIMESTAMP(),
              deletion_requested_at = COALESCE(deletion_requested_at, UTC_TIMESTAMP())
          WHERE id = :uid',
         [':email' => $anonEmail, ':phone' => $anonPhone, ':name' => USTANOMI_DELETED_USER_NAME, ':uid' => $userId]],
    ];
}

/**
 * Table each statement writes, in order ("UPDATE t" / "DELETE FROM t"), for
 * tests and audit logs.
 *
 * @param list<array{0: string, 1: array}> $statements
 * @return list<string>
 */
function account_deletion_tables(array $statements): array
{
    $out = [];
    foreach ($statements as [$sql]) {
        if (preg_match('/^\s*(?:UPDATE|DELETE\s+FROM)\s+([a-z_]+)/i', $sql, $m) !== 1) {
            throw new InvalidArgumentException('unrecognised statement: ' . $sql);
        }
        $out[] = $m[1];
    }
    return $out;
}

/** Runs the list in order inside the caller's transaction. */
function run_account_deletion(PDO $pdo, array $statements): void
{
    foreach ($statements as [$sql, $params]) {
        $pdo->prepare($sql)->execute($params);
    }
}
