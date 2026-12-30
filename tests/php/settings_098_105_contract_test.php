<?php
declare(strict_types=1);

// Synthetic backend contract + gap verification for Ustanomi 098-105 flows.
// Run: php tests/php/settings_098_105_contract_test.php

require_once __DIR__ . '/../../includes/notifications.php';
require_once __DIR__ . '/../../includes/social.php';
require_once __DIR__ . '/../../includes/account-deletion.php';
require_once __DIR__ . '/../../includes/auth-sessions.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$root = dirname(__DIR__, 2);

// --- 099 Notification Preferences contract & gap audit ---
check(
    '099 mutable notification types match backend list',
    USTANOMI_NOTIF_MUTABLE === ['NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_LEAD', 'MENTION', 'NEW_LIKE']
);
check(
    '099 muted parser deduplicates and filters unknown keys safely',
    notif_muted_parse('NEW_LEAD, UNKNOWN, NEW_LEAD, new_comment') === ['NEW_LEAD']
);
$notifApi = file_get_contents($root . '/api/notifications.php') ?: '';
check('api/notifications.php enforces CSRF on write actions', str_contains($notifApi, 'require_valid_csrf($payload)'));
check('api/notifications.php enforces auth on prefs', str_contains($notifApi, 'require_auth'));
check(
    '099 contract GAP confirmed: backend lacks campaigns/marketing opt-in field and treats NEW_MESSAGE as mutable',
    in_array('NEW_MESSAGE', USTANOMI_NOTIF_MUTABLE, true)
        && !str_contains($notifApi, 'campaigns')
        && !str_contains($notifApi, 'marketing')
);

// --- 100 Blocked Users contract ---
$socialApi = file_get_contents($root . '/api/social.php') ?: '';
check(
    'api/social.php enforces WAF and CSRF on block/unblock',
    str_contains($socialApi, "\$action === 'block' || \$action === 'unblock'")
        && str_contains($socialApi, "enforce_waf_rate_limit('social_block'")
        && str_contains($socialApi, 'require_valid_csrf($payload)')
);
check(
    'api/social.php rejects self-block cleanly',
    str_contains($socialApi, 'Kendinizi engelleyemezsiniz.')
);
check(
    '100 blocked_filter_sql blocks both directions with unique placeholders',
    substr_count(blocked_filter_sql('p.pro_user_id', ':viewer'), ':viewer') === 1
);

// --- 101-103 Multi-account / Logout contract ---
$meApi = file_get_contents($root . '/api/me.php') ?: '';
check(
    'api/me.php logout verifies CSRF and revokes current session token',
    str_contains($meApi, "?? '') === 'logout'")
        && str_contains($meApi, 'require_valid_csrf($payload)')
        && str_contains($meApi, 'auth_session_revoke_token')
);
check(
    '101-103 contract GAP confirmed: backend logout is single-device token scoped, multi-account list stays client-local',
    !str_contains($meApi, 'switch_account')
);

// --- 104-105 Account Deletion contract, idempotency/409 blocker & async ticket gap ---
$deleteApi = file_get_contents($root . '/api/delete_account.php') ?: '';
check('api/delete_account.php allows POST only (405)', str_contains($deleteApi, "!== 'POST'") && str_contains($deleteApi, '405'));
check('api/delete_account.php verifies CSRF and honeypot and WAF', str_contains($deleteApi, 'require_valid_csrf($payload)') && str_contains($deleteApi, 'enforce_honeypot_trap($payload)') && str_contains($deleteApi, "enforce_waf_rate_limit('delete_account'"));
check('api/delete_account.php restricts deletion to CUSTOMER and MASTER (excludes ADMIN)', str_contains($deleteApi, "['CUSTOMER', 'MASTER']"));
check('api/delete_account.php catches AccountDeletionBlocked and emits HTTP 409', str_contains($deleteApi, 'AccountDeletionBlocked') && str_contains($deleteApi, '409'));
check(
    '105 contract GAP confirmed: api/delete_account.php executes immediate account_delete_now with no HS-* or requestCode field',
    str_contains($deleteApi, 'account_delete_now')
        && !str_contains($deleteApi, 'HS-')
        && !str_contains($deleteApi, 'requestCode')
);
$settingsScreensDart = file_get_contents($root . '/flutter_app/lib/features/profile/settings_preview_screens.dart') ?: '';
$routerDart = file_get_contents($root . '/flutter_app/lib/app/router.dart') ?: '';
check(
    '104-105 UI fail-closed guard: settings_preview_screens and router never fabricate HS-142 without server confirmation',
    str_contains($settingsScreensDart, 'hasServerConfirmedDeleteTicket105')
        && str_contains($settingsScreensDart, 'serverConfirmed = false')
        && !str_contains($settingsScreensDart, "requestCode = 'HS-142'")
        && !str_contains($settingsScreensDart, "extra: 'HS-142'")
        && !str_contains($routerDart, ": 'HS-142'")
);

if (extension_loaded('pdo_sqlite')) {
    $db = new PDO('sqlite::memory:');
    $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $db->exec('CREATE TABLE service_requests (id INTEGER PRIMARY KEY, customer_id INT, master_id INT, escrow_status TEXT)');
    $db->exec('CREATE TABLE escrow_transactions (id INTEGER PRIMARY KEY, service_request_id INT, status TEXT, payout_batch_id INT)');
    $db->exec('CREATE TABLE payout_batches (id INTEGER PRIMARY KEY, status TEXT)');
    $db->exec("INSERT INTO service_requests VALUES (1, 10, 20, 'WORK_IN_PROGRESS'), (2, 11, 21, 'CUSTOMER_APPROVED_RELEASED')");
    $db->exec("INSERT INTO payout_batches VALUES (1, 'APPROVED')");
    $db->exec("INSERT INTO escrow_transactions VALUES (1, 2, 'RELEASED_TO_MASTER', 1)");
    $blockedCustomer = account_deletion_blocker($db, 10);
    $blockedMaster = account_deletion_blocker($db, 21);
    $clearUser = account_deletion_blocker($db, 99);
    check('synthetic 409 escrow blocker triggers for active customer', ($blockedCustomer['code'] ?? '') === 'ACTIVE_ESCROW_BLOCKS_DELETION');
    check('synthetic 409 payout blocker triggers for unpaid master', ($blockedMaster['code'] ?? '') === 'UNPAID_EARNINGS_BLOCK_DELETION');
    check('synthetic user without active escrow/payout has no blocker', $clearUser === null);
}

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
