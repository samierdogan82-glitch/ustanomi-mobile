<?php
declare(strict_types=1);

// Run: php tests/php/marketplace_notifications_test.php   (exit code 1 on failure)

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

$ctx = [
    'leadId'       => 42,
    'leadTitle'    => 'Sigorta panosu yenileme',
    'proName'      => 'Usta Mehmet',
    'customerName' => 'Ayşe K.',
    'priceKurus'   => 140000,
    'jobCode'      => 'JOB-42-7',
    'jobTitle'     => 'Sigorta panosu yenileme',
    'decision'     => 'PARTIAL_SETTLEMENT',
    'refundKurus'  => 70000,
    'payoutKurus'  => 61600,
    'reason'       => 'Belge okunaksız',
];

// Every event yields the four keys, a known type, a deep link the server and the app accept.
foreach (USTANOMI_MARKETPLACE_EVENTS as $event) {
    $n = marketplace_notification($event, $ctx);
    check("$event has the 4 keys", array_keys($n) === ['type', 'title', 'body', 'deepLink']);
    check("$event type is storable", in_array($n['type'], USTANOMI_NOTIF_TYPES, true));
    check("$event title fits the column", $n['title'] !== '' && mb_strlen($n['title']) <= 120);
    check("$event body fits the column", mb_strlen($n['body']) <= 255);
    check("$event link passes notification_deep_link_ok", notification_deep_link_ok($n['deepLink']));
    check("$event link is a known app route", notification_route_known($n['deepLink']));
    // Empty context must still produce text, never throw.
    $bare = marketplace_notification($event, []);
    check("$event works without context", $bare['title'] !== '' && notification_deep_link_ok($bare['deepLink']));
}

// Payout sent: amount in the body, always delivered (not a mutable type).
$payout = marketplace_notification('PAYOUT_SENT', ['priceKurus' => 105601]);
check('payout sent names the amount', str_contains($payout['body'], '1.056,01'));
check('payout sent cannot be muted', !in_array($payout['type'], USTANOMI_NOTIF_MUTABLE, true));

// Likes: a storable type the user may turn off.
check('NEW_LIKE is storable and mutable', in_array('NEW_LIKE', USTANOMI_NOTIF_TYPES, true) && in_array('NEW_LIKE', USTANOMI_NOTIF_MUTABLE, true));

// Routing per recipient.
check('new offer sends the customer to the offer list', marketplace_notification('NEW_OFFER', $ctx)['deepLink'] === '/requests/42/offers');
check('accepted sends the pro to jobs', marketplace_notification('OFFER_ACCEPTED', $ctx)['deepLink'] === '/jobs');
check('rejected sends the pro to the pro view of the lead', marketplace_notification('OFFER_REJECTED', $ctx)['deepLink'] === '/requests/42/offer');
foreach (['JOB_STARTED', 'JOB_APPROVED', 'JOB_RESOLVED'] as $e) {
    check("$e links to /jobs", marketplace_notification($e, $ctx)['deepLink'] === '/jobs');
}
check('dispute sends the pro to the dispute screen', marketplace_notification('JOB_DISPUTED', ['jobCode' => '17'] + $ctx)['deepLink'] === '/jobs/17/dispute');
check('dispute without a numeric id falls back to jobs', marketplace_notification('JOB_DISPUTED', ['jobCode' => 'UST-2026-1'])['deepLink'] === '/jobs');
check('/jobs/17/dispute is a known route', notification_route_known('/jobs/17/dispute'));
check('KYC links to profile', marketplace_notification('KYC_APPROVED', $ctx)['deepLink'] === '/profile'
    && marketplace_notification('KYC_REJECTED', $ctx)['deepLink'] === '/profile');

// Types.
check('new offer type', marketplace_notification('NEW_OFFER', $ctx)['type'] === 'NEW_OFFER');
check('accepted/rejected have their own types', marketplace_notification('OFFER_ACCEPTED', $ctx)['type'] === 'OFFER_ACCEPTED'
    && marketplace_notification('OFFER_REJECTED', $ctx)['type'] === 'OFFER_REJECTED');
check('job events are JOB_STATUS', marketplace_notification('JOB_DISPUTED', $ctx)['type'] === 'JOB_STATUS');
check('kyc is SYSTEM', marketplace_notification('KYC_REJECTED', $ctx)['type'] === 'SYSTEM');

// Money is formatted Turkish style from kuruş.
check('money helper', notification_money_tl(140000) === '1.400,00 ₺' && notification_money_tl(61600) === '616,00 ₺');
check('new offer body carries pro, lead and price', marketplace_notification('NEW_OFFER', $ctx)['body'] === 'Usta Mehmet · Sigorta panosu yenileme · 1.400,00 ₺');
check('partial settlement body carries both amounts', str_contains(marketplace_notification('JOB_RESOLVED', $ctx)['body'], '616,00 ₺')
    && str_contains(marketplace_notification('JOB_RESOLVED', $ctx)['body'], '700,00 ₺'));
check('full refund wording', str_contains(marketplace_notification('JOB_RESOLVED', ['decision' => 'FULL_REFUND_TO_CUSTOMER'])['body'], 'iade'));
check('kyc rejection carries the reason', str_contains(marketplace_notification('KYC_REJECTED', $ctx)['body'], 'Belge okunaksız'));
check('new offer without price has no separator', !str_contains(marketplace_notification('NEW_OFFER', ['leadId' => 1])['body'], '₺'));

// Unknown events are refused rather than silently stored.
try {
    marketplace_notification('SOMETHING_ELSE', []);
    check('unknown event throws', false);
} catch (InvalidArgumentException) {
    check('unknown event throws', true);
}

// The actor never hears about their own action; duplicates and junk ids are dropped.
check('actor excluded', marketplace_recipients([7, 9, 7], 7) === [9]);
check('null and zero dropped', marketplace_recipients([null, 0, '12', 12, -3], 1) === [12]);
check('empty when only actor', marketplace_recipients([5], 5) === []);

// Deep link allow-list.
check('/jobs ok', notification_deep_link_ok('/jobs') && notification_route_known('/jobs'));
check('/profile ok', notification_route_known('/profile'));
check('offers route ok', notification_route_known('/requests/42/offers'));
check('pro offer route ok', notification_route_known('/requests/42/offer'));
check('unknown route refused by the list', !notification_route_known('/admin/x') && !notification_route_known('/requests/42/offers/extra'));
check('external refused', !notification_deep_link_ok('https://evil.example/jobs') && !notification_deep_link_ok('//evil.example'));
check('traversal refused', !notification_deep_link_ok('/jobs/../admin'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
