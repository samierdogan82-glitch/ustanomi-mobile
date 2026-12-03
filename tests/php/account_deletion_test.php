<?php
declare(strict_types=1);

// Run: php tests/php/account_deletion_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/account-deletion.php';
require_once __DIR__ . '/../../includes/messaging.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$uid   = 42;
$email = deleted_user_email($uid, 'ab12cd34');
$phone = deleted_user_phone($uid);
$stmts = account_deletion_statements($uid, $email, $phone);
$tables = account_deletion_tables($stmts);
$flat = static fn(string $sql): string => preg_replace('/\s+/', ' ', trim($sql)) ?? '';

// Placeholders: unique per user, never a real contact.
check('email is per-user placeholder', $email === 'deleted_42_ab12cd34@anon.ustanomi.local');
check('email nonce validated', (static function () use ($uid): bool {
    try {
        deleted_user_email($uid, 'not-hex!');
        return false;
    } catch (InvalidArgumentException) {
        return true;
    }
})());
check('phone fits VARCHAR(20) and is not digits', strlen($phone) <= 20 && preg_match('/^\d+$/', $phone) !== 1);
check('rejects bad user id', (static function (): bool {
    try {
        account_deletion_statements(0, 'x@y', 'p');
        return false;
    } catch (InvalidArgumentException) {
        return true;
    }
})());

// The ordered table list: content first, counters before the rows they
// count, the users row last.
check('table order', $tables === [
    'talent_posts',
    'pro_stories',
    'talent_posts',      // comments_count fix
    'talent_comments',
    'pro_social_profiles', // followers_count fix
    'pro_follows',
    'talent_posts',      // likes_count fix
    'talent_likes',
    'talent_saves',
    'talent_comment_likes',
    'talent_post_views', // watch history
    'device_push_tokens',
    'pro_social_profiles',
    'dm_messages',
    'dm_message_reactions',
    'dm_thread_states',
    'dm_thread_mutes',
    'story_poll_votes',
    'story_question_answers',
    'close_friends',
    'story_audience',
    'story_highlights',
    'business_profiles',
    'user_kyc_identities',
    'uploaded_documents', // KYC scans only
    'pro_payout_profiles',
    'user_notifications',
    'story_views',
    'user_blocks',
    'password_reset_tokens',
    'dm_media_uploads',
    'leads',              // phone number only
    'user_identities',
    'users',
]);
check('users row is last', end($tables) === 'users');
$leadSql = implode(' ', array_column(array_filter($stmts, static fn(array $x): bool => str_contains($x[0], 'UPDATE leads')), 0));
check('leads keep everything but the phone number', $leadSql === 'UPDATE leads SET phone = :lphone WHERE owner_customer_id = :uid');
check('KYC scans and IBAN removed', in_array('pro_payout_profiles', $tables, true) && in_array('uploaded_documents', $tables, true));

// Legal retention: money tables are never touched.
foreach (['service_requests', 'escrow_transactions', 'ledger_transactions', 'pro_offers', 'user_consents'] as $kept) {
    check("$kept untouched", !in_array($kept, $tables, true));
}

// Content is marked, not removed; DMs keep their rows.
$sqlFor = static function (string $table, int $nth = 0) use ($stmts, $tables, $flat): string {
    $seen = 0;
    foreach ($tables as $i => $t) {
        if ($t === $table && $seen++ === $nth) {
            return $flat($stmts[$i][0]);
        }
    }
    return '';
};
check('posts marked DELETED with deleted_at', str_contains($sqlFor('talent_posts'), 'moderation_state = "DELETED"')
    && str_contains($sqlFor('talent_posts'), 'deleted_at = COALESCE(deleted_at, UTC_TIMESTAMP())'));
check('stories marked DELETED', str_contains($sqlFor('pro_stories'), 'moderation_state = "DELETED"'));
check('comments marked DELETED', str_contains($sqlFor('talent_comments'), 'moderation_state = "DELETED"'));
check('comment counter only counts VISIBLE', str_contains($sqlFor('talent_posts', 1), 'moderation_state = "VISIBLE"')
    && str_contains($sqlFor('talent_posts', 1), 'comments_count'));
check('followers_count never negative', str_contains($sqlFor('pro_social_profiles'), 'GREATEST(sp.followers_count, 1) - 1'));
check('follows removed both ways', str_contains($sqlFor('pro_follows'), 'follower_user_id = :uid OR target_user_id = :uid2'));
check('likes_count fixed before likes deleted', str_contains($sqlFor('talent_posts', 2), 'likes_count')
    && array_search('talent_likes', $tables, true) > 6);
check('dm bodies blanked, rows kept', str_starts_with($sqlFor('dm_messages'), 'UPDATE dm_messages SET message_body = ""')
    && !str_contains($sqlFor('dm_messages'), 'DELETE'));
check('only own messages blanked', str_contains($sqlFor('dm_messages'), 'sender_user_id = :uid')
    && !str_contains($sqlFor('dm_messages'), 'recipient_user_id'));
check('pro profile deleted (handle freed)', str_starts_with($sqlFor('pro_social_profiles', 1), 'DELETE FROM pro_social_profiles'));
// An Apple/Google identity left behind would sign the person straight back
// into the anonymised account.
check('sign-in identities deleted', str_starts_with($sqlFor('user_identities'), 'DELETE FROM user_identities WHERE user_id = :uid'));
check('push tokens deleted', str_starts_with($sqlFor('device_push_tokens'), 'DELETE FROM device_push_tokens'));

// Anonymisation of the users row.
[$usersSql, $usersParams] = $stmts[count($stmts) - 1];
$usersFlat = $flat($usersSql);
check('users: full_name param', $usersParams[':name'] === 'Silinmiş Kullanıcı' && str_contains($usersFlat, 'full_name = :name'));
check('users: email/phone params', $usersParams[':email'] === $email && $usersParams[':phone'] === $phone);
check('users: deactivated', str_contains($usersFlat, 'is_active = 0'));
check('users: deleted_at stamped', str_contains($usersFlat, 'deleted_at = UTC_TIMESTAMP()'));
check('users: password cleared', str_contains($usersFlat, 'password_hash = ""'));
check('users: bio cleared', str_contains($usersFlat, 'bio = NULL'));
check('users: avatar cleared', str_contains($usersFlat, 'avatar_path = NULL'));
check('users: handle freed, city cleared', str_contains($usersFlat, 'handle = NULL, city = NULL'));
check('users: scoped to the id', str_contains($usersFlat, 'WHERE id = :uid') && $usersParams[':uid'] === $uid);
check('users: no DELETE', !str_contains($usersFlat, 'DELETE'));

// Every statement is scoped to this user, with params matching placeholders.
$allScoped = true;
foreach ($stmts as [$sql, $params]) {
    preg_match_all('/:[a-z_0-9]+/', $sql, $m);
    $placeholders = array_values(array_unique($m[0]));
    sort($placeholders);
    $keys = array_keys($params);
    sort($keys);
    if ($placeholders !== $keys || !in_array($uid, $params, true)) {
        $allScoped = false;
    }
}
check('every statement binds exactly its placeholders and the user id', $allScoped);
check('no literal user id in sql', !array_filter($stmts, static fn(array $s): bool => str_contains($s[0], (string)$uid)));

// Chat rendering of a deleted counterpart.
$live = dm_person_from_row(['id' => 7, 'full_name' => 'Usta Mehmet', 'role' => 'MASTER', 'is_verified_master' => 1,
    'is_active' => 1, 'deleted_at' => null, 'handle' => 'mehmet.elektrik'], 7);
check('live user keeps name and handle', $live['name'] === 'Usta Mehmet' && $live['handle'] === '@mehmet.elektrik'
    && $live['isPro'] && $live['isVerified'] && !$live['isDeleted']);

$gone = dm_person_from_row(['id' => 7, 'full_name' => 'Silinmiş Kullanıcı', 'role' => 'MASTER', 'is_verified_master' => 1,
    'is_active' => 0, 'deleted_at' => '2026-11-29 10:00:00', 'handle' => null], 7);
check('deleted user renders placeholder', $gone['name'] === 'Silinmiş Kullanıcı' && $gone['isDeleted']);
check('deleted user has no handle, no badges', $gone['handle'] === null && !$gone['isPro'] && !$gone['isVerified']);
check('deleted user keeps id for thread code', $gone['userId'] === 7);
check('missing row is deleted too', dm_person_from_row(null, 9)['name'] === 'Silinmiş Kullanıcı'
    && dm_person_from_row(null, 9)['isDeleted']);
check('deleted_at alone is enough', dm_person_from_row(['full_name' => 'X', 'is_active' => 1,
    'deleted_at' => '2026-01-01 00:00:00'], 3)['isDeleted']);
check('person payload is JSON-safe', json_encode($gone, JSON_UNESCAPED_UNICODE) !== false);

// Who may be deleted: one rule for the user's own request and the admin queue.
if (extension_loaded('pdo_sqlite')) {
    $db = new PDO('sqlite::memory:');
    $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $db->exec('CREATE TABLE service_requests (id INTEGER PRIMARY KEY, customer_id INT, master_id INT, escrow_status TEXT)');
    $db->exec('CREATE TABLE escrow_transactions (id INTEGER PRIMARY KEY, service_request_id INT, status TEXT, payout_batch_id INT)');
    $db->exec('CREATE TABLE payout_batches (id INTEGER PRIMARY KEY, status TEXT)');
    $db->exec("INSERT INTO service_requests VALUES (1, 10, 20, 'FUNDS_HELD_IN_POOL'), (2, 11, 21, 'CUSTOMER_APPROVED_RELEASED'), (3, 12, 22, 'CUSTOMER_APPROVED_RELEASED')");
    $db->exec("INSERT INTO payout_batches VALUES (1, 'PAID'), (2, 'APPROVED')");
    $db->exec("INSERT INTO escrow_transactions VALUES (1, 2, 'RELEASED_TO_MASTER', 2), (2, 3, 'RELEASED_TO_MASTER', 1)");
    check('customer with pool money is blocked', account_deletion_blocker($db, 10)['code'] === 'ACTIVE_ESCROW_BLOCKS_DELETION');
    check('pro with pool money is blocked', account_deletion_blocker($db, 20)['code'] === 'ACTIVE_ESCROW_BLOCKS_DELETION');
    check('pro with an unpaid payout is blocked', account_deletion_blocker($db, 21)['code'] === 'UNPAID_EARNINGS_BLOCK_DELETION');
    check('pro paid out, customer done: deletable', account_deletion_blocker($db, 22) === null && account_deletion_blocker($db, 11) === null);
    $threw = null;
    try {
        account_delete_now($db, 10);
    } catch (AccountDeletionBlocked $e) {
        $threw = $e->errorCode;
    }
    check('account_delete_now refuses before touching anything', $threw === 'ACTIVE_ESCROW_BLOCKS_DELETION');
} else {
    echo "SKIPPED: pdo_sqlite not loaded (deletion blocker)\n";
}

// Wiring: both endpoints share the deletion; the admin needs a recorded request.
$self = (string)file_get_contents(__DIR__ . '/../../api/delete_account.php');
check('user endpoint uses the shared deletion', str_contains($self, 'account_delete_now($pdo, $uid)') && str_contains($self, 'account_deletion_finish($done)'));
$adm = (string)file_get_contents(__DIR__ . '/../../api/admin/users.php');
$proc = substr($adm, (int)strpos($adm, "\$action === 'process_deletion'"), 2400);
check('admin deletion needs a recorded request', str_contains($proc, "'NO_DELETION_REQUEST'") && str_contains($proc, 'deletion_requested_at FROM users WHERE id = :id FOR UPDATE'));
check('admin deletion is the full one (content, files, sessions)', str_contains($proc, 'account_delete_now($pdo, $userId)') && str_contains($proc, 'account_deletion_finish($done)'));
check('admin deletion is SUPER_ADMIN only and audited', str_contains($proc, "require_admin_permission('users.delete')") && str_contains($proc, "'USER_DELETED_ANONYMIZED'"));
$rec = substr($adm, (int)strpos($adm, "\$action === 'record_deletion_request'"), 1200);
check('recording a request needs users.delete and a reason', str_contains($rec, "require_admin_permission('users.delete')") && str_contains($rec, 'require_admin_reason($payload)'));
$queue = substr($adm, (int)strpos($adm, "\$action === 'deletion_queue'"), 1200);
check('queue uses the same blocker as the deletion', str_contains($queue, 'account_deletion_blocker($pdo,') && str_contains($queue, "'blocked_reason'"));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
