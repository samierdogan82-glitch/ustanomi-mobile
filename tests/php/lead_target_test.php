<?php
declare(strict_types=1);

// Run: php tests/php/lead_target_test.php   (exit code 1 on failure)
// Direct hire bridge: a lead addressed to one pro (includes/leads.php lead_target_*).

require_once __DIR__ . '/../../includes/leads.php';
require_once __DIR__ . '/../../includes/notifications.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Payload parsing -------------------------------------------------------
$t = lead_target_payload([]);
check('no target -> nulls, no error', $t === ['proUserId' => null, 'postId' => null, 'error' => null]);
$t = lead_target_payload(['targetProUserId' => 42, 'sourceTalentPostId' => 7]);
check('ints pass through', $t['proUserId'] === 42 && $t['postId'] === 7 && $t['error'] === null);
$t = lead_target_payload(['targetProUserId' => '42', 'sourceTalentPostId' => ' 7 ']);
check('numeric strings accepted', $t['proUserId'] === 42 && $t['postId'] === 7);
$t = lead_target_payload(['targetProUserId' => 42.0]);
check('whole float accepted', $t['proUserId'] === 42 && $t['error'] === null);
$t = lead_target_payload(['targetProUserId' => '', 'sourceTalentPostId' => null]);
check('empty strings mean no target', $t['proUserId'] === null && $t['error'] === null);
check('zero refused', lead_target_payload(['targetProUserId' => 0])['error']['errorCode'] === 'INVALID_TARGET');
check('negative refused', lead_target_payload(['targetProUserId' => -3])['error']['status'] === 400);
check('text refused', lead_target_payload(['targetProUserId' => 'abc'])['error'] !== null);
check('sql-ish refused', lead_target_payload(['targetProUserId' => '1 OR 1=1'])['error'] !== null);
check('bad post id refused even with good pro', lead_target_payload(['targetProUserId' => 5, 'sourceTalentPostId' => 'x'])['error'] !== null);
$t = lead_target_payload(['sourceTalentPostId' => 9]);
check('post without pro is dropped', $t['proUserId'] === null && $t['postId'] === null && $t['error'] === null);

// --- Target validation -----------------------------------------------------
$pro = static fn(array $extra = []): array => $extra + [
    'id'                 => 20,
    'role'               => 'MASTER',
    'is_verified_master' => 1,
    'is_active'          => 1,
    'is_suspended'       => 0,
    'deleted_at'         => null,
];
check('verified pro accepted', lead_target_error($pro(), 7, false) === null);
check('missing row is 404', lead_target_error(false, 7, false)['errorCode'] === 'TARGET_PRO_NOT_FOUND'
    && lead_target_error(null, 7, false)['status'] === 404);
check('deleted account is 404', lead_target_error($pro(['deleted_at' => '2026-01-01 00:00:00']), 7, false)['errorCode'] === 'TARGET_PRO_NOT_FOUND');
check('inactive account is 404', lead_target_error($pro(['is_active' => 0]), 7, false)['status'] === 404);
check('self target refused', lead_target_error($pro(['id' => 7]), 7, false)['errorCode'] === 'TARGET_SELF');
check('customer is not a pro', lead_target_error($pro(['role' => 'CUSTOMER']), 7, false)['errorCode'] === 'TARGET_NOT_PRO');
check('admin is not a pro', lead_target_error($pro(['role' => 'ADMIN']), 7, false)['status'] === 400);
check('suspended pro refused with 409', lead_target_error($pro(['is_suspended' => 1]), 7, false)['errorCode'] === 'TARGET_PRO_SUSPENDED');
check('unverified pro refused', lead_target_error($pro(['is_verified_master' => 0]), 7, false)['errorCode'] === 'TARGET_PRO_NOT_VERIFIED');
check('block in either direction is 403', lead_target_error($pro(), 7, true)['errorCode'] === 'TARGET_BLOCKED'
    && lead_target_error($pro(), 7, true)['status'] === 403);
check('messages are Turkish', str_contains(lead_target_error($pro(), 7, true)['message'], 'gönderemezsiniz'));

// --- Visibility ------------------------------------------------------------
$sql = lead_pro_visibility_sql(':pro_id', ':pro_id2');
check('visibility sql uses both placeholders once', substr_count($sql, ':pro_id2') === 1 && substr_count($sql, ':pro_id') === 2);
check('visibility sql keeps untargeted open leads', str_contains($sql, 'target_pro_user_id IS NULL'));
check('visibility sql keeps assigned leads', str_contains($sql, 'assigned_pro_user_id = :pro_id2'));
check('visibility sql quotes the state with double quotes', str_contains($sql, 'state = "OPEN_FOR_OFFERS"'));
try {
    lead_pro_visibility_sql(':a', ':a');
    check('same placeholder twice refused', false);
} catch (InvalidArgumentException) {
    check('same placeholder twice refused', true);
}
try {
    lead_pro_visibility_sql('1; DROP TABLE leads', ':b');
    check('bad placeholder refused', false);
} catch (InvalidArgumentException) {
    check('bad placeholder refused', true);
}

$open = static fn(array $extra = []): array => $extra + [
    'owner_customer_id'    => 7,
    'state'                => 'OPEN_FOR_OFFERS',
    'assigned_pro_user_id' => null,
    'target_pro_user_id'   => null,
];
check('owner sees own lead', lead_visible_to($open(), 7, 'CUSTOMER'));
check('other customer does not', !lead_visible_to($open(), 8, 'CUSTOMER'));
check('any pro sees an untargeted open lead', lead_visible_to($open(), 20, 'MASTER'));
check('target pro sees the targeted lead', lead_visible_to($open(['target_pro_user_id' => 20]), 20, 'MASTER'));
check('other pro does not see the targeted lead', !lead_visible_to($open(['target_pro_user_id' => 20]), 21, 'MASTER'));
check('owner still sees the targeted lead', lead_visible_to($open(['target_pro_user_id' => 20]), 7, 'CUSTOMER'));
check('assigned pro keeps seeing a closed lead', lead_visible_to($open(['state' => 'OFFER_ACCEPTED', 'assigned_pro_user_id' => 21]), 21, 'MASTER'));
check('pro does not see a closed unassigned lead', !lead_visible_to($open(['state' => 'CANCELLED']), 20, 'MASTER'));
check('admin sees everything', lead_visible_to($open(['target_pro_user_id' => 20]), 1, 'ADMIN'));
check('anonymous sees nothing', !lead_visible_to($open(), 0, 'MASTER'));

// --- Notification ----------------------------------------------------------
check('NEW_LEAD_FOR_YOU is a marketplace event', in_array('NEW_LEAD_FOR_YOU', USTANOMI_MARKETPLACE_EVENTS, true));
check('NEW_LEAD is a storable type', in_array('NEW_LEAD', USTANOMI_NOTIF_TYPES, true));
$n = marketplace_notification('NEW_LEAD_FOR_YOU', ['leadId' => 42, 'leadTitle' => 'Pano yenileme', 'customerName' => 'Ayşe K.', 'city' => 'İzmir']);
check('type is NEW_LEAD', $n['type'] === 'NEW_LEAD');
check('title says it is personal', str_contains($n['title'], 'Sana özel'));
check('body names customer, lead and city', str_contains($n['body'], 'Ayşe K.') && str_contains($n['body'], 'Pano yenileme') && str_contains($n['body'], 'İzmir'));
check('body fits the column', mb_strlen($n['body']) <= 255 && mb_strlen($n['title']) <= 120);
check('link opens the pro view of the lead', $n['deepLink'] === '/requests/42/offer');
check('link is a known route', notification_route_known($n['deepLink']) && notification_deep_link_ok($n['deepLink']));
$bare = marketplace_notification('NEW_LEAD_FOR_YOU', []);
check('works without context', $bare['title'] !== '' && !str_contains($bare['body'], ' ·  · ') && $bare['deepLink'] === '/requests/0/offer');
check('customer is never notified about own lead', marketplace_recipients([20, 7], 7) === [20]);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
