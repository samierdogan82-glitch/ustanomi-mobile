<?php
declare(strict_types=1);

/**
 * Account deletion (api/delete_account.php, admin KVKK queue in
 * api/admin/users.php). KVKK Art. 7 / App Store 5.1.1(v).
 *
 * The user's own content disappears (posts, stories, comments marked DELETED;
 * likes, saves, follows, push tokens and the pro profile removed), their DM
 * bodies are blanked, and the users row is anonymised but kept: escrow and
 * ledger rows reference it and must survive for the legal retention period.
 *
 * The statement list is pure, so tests/php/account_deletion_test.php can
 * assert it (tables, order, anonymisation values) without a database.
 */

require_once __DIR__ . '/media-quarantine.php';
require_once __DIR__ . '/auth-sessions.php';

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
          WHERE author_user_id = :uid', $u],
        ['UPDATE pro_stories SET moderation_state = "DELETED" WHERE author_user_id = :uid', $u],
        // Comments on other people's posts: counter first, then the rows.
        ['UPDATE talent_posts p
          JOIN (SELECT talent_post_id, COUNT(*) AS c FROM talent_comments
                WHERE user_id = :uid AND moderation_state = "VISIBLE" GROUP BY talent_post_id) x
            ON x.talent_post_id = p.id
          SET p.comments_count = GREATEST(p.comments_count, x.c) - x.c', $u],
        ['UPDATE talent_comments SET moderation_state = "DELETED" WHERE user_id = :uid', $u],
        // Follows in both directions; the pros this user followed lose one follower.
        ['UPDATE pro_social_profiles sp JOIN pro_follows f ON f.target_user_id = sp.user_id
          SET sp.followers_count = GREATEST(sp.followers_count, 1) - 1
          WHERE f.follower_user_id = :uid', $u],
        ['DELETE FROM pro_follows WHERE follower_user_id = :uid OR target_user_id = :uid2', [':uid' => $userId, ':uid2' => $userId]],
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
        ['DELETE FROM dm_thread_mutes WHERE user_id = :uid', $u],
        ['DELETE FROM story_poll_votes WHERE user_id = :uid', $u],
        ['DELETE FROM story_question_answers WHERE user_id = :uid', $u],
        ['DELETE FROM close_friends WHERE owner_user_id = :uid OR friend_user_id = :uid2', [':uid' => $userId, ':uid2' => $userId]],
        ['DELETE FROM story_audience WHERE user_id = :uid', $u],
        ['DELETE FROM story_highlights WHERE owner_user_id = :uid', $u],
        ['DELETE FROM business_profiles WHERE user_id = :uid', $u],
        // Identity documents: the KYC row, then the uploaded scans (files are
        // deleted by the caller after commit, see account_deletion_files()).
        ['DELETE FROM user_kyc_identities WHERE user_id = :uid', $u],
        ['DELETE FROM uploaded_documents WHERE uploader_user_id = :uid AND doc_category IN ("ID_CARD", "CERTIFICATE", "KYC_DOCUMENT", "MEB_MYK_CERTIFICATE")', $u],
        ['DELETE FROM uploaded_documents WHERE uploader_user_id = :uid AND doc_category = "LEAD_PHOTO" AND service_request_id IS NULL AND NOT EXISTS (SELECT 1 FROM leads l WHERE l.id = uploaded_documents.lead_id AND l.assigned_job_id IS NOT NULL)', $u],
        // Bank details (IBAN) and other personal leftovers.
        ['DELETE FROM pro_payout_profiles WHERE user_id = :uid', $u],
        ['DELETE FROM user_notifications WHERE user_id = :uid', $u],
        ['DELETE FROM story_views WHERE viewer_user_id = :uid', $u],
        ['DELETE FROM user_blocks WHERE blocker_user_id = :uid OR blocked_user_id = :uid2', [':uid' => $userId, ':uid2' => $userId]],
        ['DELETE FROM password_reset_tokens WHERE user_id = :uid', $u],
        ['DELETE FROM dm_media_uploads WHERE uploader_user_id = :uid', $u],
        // Class A(a) & A(b): remove addresses on all owned leads and copied WORKSHOP addresses on pro's leads.
        ['DELETE FROM lead_addresses WHERE lead_id IN (SELECT id FROM leads WHERE owner_customer_id = :uid)', $u],
        ['DELETE FROM lead_addresses WHERE lead_id IN (SELECT id FROM leads WHERE assigned_pro_user_id = :uid AND service_location = "WORKSHOP")', $u],
        // Paid requests keep their row/details (until Class B retention); unpaid lead details are scrubbed immediately.
        ['UPDATE leads SET phone = :lphone WHERE owner_customer_id = :uid', [':lphone' => $anonPhone, ':uid' => $userId]],
        ['UPDATE leads SET details = "" WHERE owner_customer_id = :uid AND assigned_job_id IS NULL', $u],
        // Apple/Google sign-in links: a leftover row would log the person
        // back into this anonymised account.
        ['DELETE FROM user_identities WHERE user_id = :uid', $u],
        // The account itself: anonymised, deactivated, stamped. Escrow and
        // ledger rows keep pointing at this id.
        ['UPDATE users
          SET email = :email, phone = :phone, full_name = :name, password_hash = "", bio = NULL, avatar_path = NULL, notif_muted = NULL,
              handle = NULL, city = NULL,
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

/**
 * Files to remove with the account, collected BEFORE the statements run:
 * KYC scans and the user's chat photos are deleted; post/story media are
 * moved out of the public folders (includes/media-quarantine.php).
 * @return array{delete: list<string>, quarantine: list<string>} paths under uploads/
 */
function account_deletion_files(PDO $pdo, int $userId): array
{
    $delete = [];
    $q = $pdo->prepare(
        'SELECT stored_filename FROM uploaded_documents
         WHERE uploader_user_id = :u
           AND (
             doc_category IN ("ID_CARD", "CERTIFICATE", "KYC_DOCUMENT", "MEB_MYK_CERTIFICATE")
             OR (
               doc_category = "LEAD_PHOTO"
               AND service_request_id IS NULL
               AND NOT EXISTS (SELECT 1 FROM leads l WHERE l.id = uploaded_documents.lead_id AND l.assigned_job_id IS NOT NULL)
             )
           )'
    );
    $q->execute([':u' => $userId]);
    foreach ($q->fetchAll(PDO::FETCH_COLUMN) as $f) {
        $delete[] = 'documents/' . $f;
    }
    $q = $pdo->prepare('SELECT media_filename FROM dm_messages WHERE sender_user_id = :u AND media_filename IS NOT NULL');
    $q->execute([':u' => $userId]);
    foreach ($q->fetchAll(PDO::FETCH_COLUMN) as $f) {
        $delete[] = 'dm/' . $f;
    }
    $quarantine = [];
    $q = $pdo->prepare('SELECT id FROM talent_posts WHERE author_user_id = :u AND moderation_state = "VISIBLE"');
    $q->execute([':u' => $userId]);
    foreach ($q->fetchAll(PDO::FETCH_COLUMN) as $postId) {
        $quarantine = array_merge($quarantine, post_media_paths($pdo, (int)$postId));
    }
    $q = $pdo->prepare('SELECT id FROM pro_stories WHERE author_user_id = :u AND moderation_state = "VISIBLE"');
    $q->execute([':u' => $userId]);
    foreach ($q->fetchAll(PDO::FETCH_COLUMN) as $storyId) {
        $p = story_media_path($pdo, (int)$storyId);
        if ($p !== null) {
            $quarantine[] = $p;
        }
    }
    return ['delete' => $delete, 'quarantine' => $quarantine];
}

/** Deletes uploads/<rel> for names we generate only (respects USTANOMI_UPLOAD_ROOT). */
function account_delete_upload_files(array $relPaths, ?string $uploadRoot = null): void
{
    $root = $uploadRoot ?? trim((string)(getenv('USTANOMI_UPLOAD_ROOT') ?: ''));
    $base = $root !== '' ? rtrim($root, '/\\') : dirname(__DIR__) . '/uploads';
    foreach ($relPaths as $rel) {
        if (is_string($rel) && preg_match('#^(documents|dm)/[a-f0-9]{32}\.[a-z0-9]{2,4}$#', $rel) === 1) {
            @unlink($base . '/' . $rel);
        }
    }
}

/** Runs the list in order inside the caller's transaction. */
function run_account_deletion(PDO $pdo, array $statements): void
{
    foreach ($statements as [$sql, $params]) {
        $pdo->prepare($sql)->execute($params);
    }
}

/**
 * Why this account cannot be deleted right now, or null. Same rule for the
 * user's own request (api/delete_account.php) and the admin KVKK queue
 * (api/admin/users.php): money in the pool, or released earnings not paid out.
 *
 * @return array{code: string, message: string}|null
 */
function account_deletion_blocker(PDO $pdo, int $userId): ?array
{
    $active = $pdo->prepare(
        "SELECT COUNT(*) FROM service_requests
         WHERE (customer_id = :u1 OR master_id = :u2)
           AND escrow_status IN ('PENDING_PAYMENT', 'FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'DISPUTED')"
    );
    $active->execute([':u1' => $userId, ':u2' => $userId]);
    if ((int)$active->fetchColumn() > 0) {
        return ['code' => 'ACTIVE_ESCROW_BLOCKS_DELETION',
            'message' => 'Bekleyen veya bloke edilmiş bir ödemeniz var. Önce aktif iş ve teslim sürecini tamamlayın.'];
    }
    $unpaid = $pdo->prepare("SELECT COUNT(*) FROM escrow_transactions t JOIN service_requests r ON r.id = t.service_request_id
        LEFT JOIN payout_batches b ON b.id = t.payout_batch_id
        WHERE r.master_id = :uid AND t.status = 'RELEASED_TO_MASTER' AND (t.payout_batch_id IS NULL OR b.status <> 'PAID')");
    $unpaid->execute([':uid' => $userId]);
    if ((int)$unpaid->fetchColumn() > 0) {
        return ['code' => 'UNPAID_EARNINGS_BLOCK_DELETION',
            'message' => 'Ödemesi henüz yapılmamış kazancınız var. Ödeme tamamlandıktan sonra hesabınızı silebilirsiniz.'];
    }
    return null;
}

final class AccountDeletionBlocked extends RuntimeException
{
    public function __construct(public readonly string $errorCode, string $message)
    {
        parent::__construct($message);
    }
}

/**
 * The whole deletion, inside the caller's transaction: blocker check, file
 * list, cleanup statements, every session revoked. Call
 * account_deletion_finish() with the result after commit.
 *
 * @return array{files: array{delete: list<string>, quarantine: list<string>}, avatar: mixed, tables: list<string>}
 * @throws AccountDeletionBlocked
 */
function account_delete_now(PDO $pdo, int $userId): array
{
    $block = account_deletion_blocker($pdo, $userId);
    if ($block !== null) {
        throw new AccountDeletionBlocked($block['code'], $block['message']);
    }
    $files = account_deletion_files($pdo, $userId);
    $avatarStmt = $pdo->prepare('SELECT avatar_path FROM users WHERE id = :id');
    $avatarStmt->execute([':id' => $userId]);
    $avatar = $avatarStmt->fetchColumn();
    $statements = account_deletion_statements(
        $userId,
        deleted_user_email($userId, bin2hex(random_bytes(4))),
        deleted_user_phone($userId)
    );
    run_account_deletion($pdo, $statements);
    auth_sessions_revoke_user($pdo, $userId, 'DELETED');
    return ['files' => $files, 'avatar' => $avatar, 'tables' => array_values(array_unique(account_deletion_tables($statements)))];
}

/** After commit: the files the rows no longer point at. */
function account_deletion_finish(array $done, ?string $uploadRoot = null): void
{
    $root = $uploadRoot ?? trim((string)(getenv('USTANOMI_UPLOAD_ROOT') ?: ''));
    $base = $root !== '' ? rtrim($root, '/\\') : dirname(__DIR__) . '/uploads';
    account_delete_upload_files($done['files']['delete'], $base);
    quarantine_uploads($done['files']['quarantine'], $base);
    $avatar = $done['avatar'];
    if (is_string($avatar) && preg_match('/^[a-f0-9]{32}\.jpg$/', $avatar) === 1) {
        @unlink($base . '/avatars/' . $avatar);
    }
}
