<?php
declare(strict_types=1);

// Run: php tests/php/leads_test.php   (exit code 1 on failure)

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

$utc = new DateTimeZone('UTC');
$now = new DateTimeImmutable('2026-11-30 12:00:00', $utc);

// Expiry: created_at + 14 days.
check('expires 14 days after creation', lead_expires_at($now) === '2026-12-14 12:00:00');

$open = static fn(array $extra = []): array => $extra + [
    'id'                => 42,
    'owner_customer_id' => 7,
    'state'             => 'OPEN_FOR_OFFERS',
    'accepted_offer_id' => null,
    'expires_at'        => '2026-12-14 12:00:00',
];

check('open lead before deadline is not expired', !lead_is_expired($open(), $now));
check('open lead at deadline is expired', lead_is_expired($open(), new DateTimeImmutable('2026-12-14 12:00:00', $utc)));
check('open lead after deadline is expired', lead_is_expired($open(), new DateTimeImmutable('2026-12-20 00:00:00', $utc)));
check('null expires_at never expires', !lead_is_expired($open(['expires_at' => null]), new DateTimeImmutable('2099-01-01', $utc)));
check('accepted lead does not expire', !lead_is_expired($open(['state' => 'OFFER_ACCEPTED']), new DateTimeImmutable('2099-01-01', $utc)));
check('cancelled lead does not expire', !lead_is_expired($open(['state' => 'CANCELLED']), new DateTimeImmutable('2099-01-01', $utc)));
check('effective state EXPIRED after deadline', lead_effective_state($open(), new DateTimeImmutable('2027-01-01', $utc)) === 'EXPIRED');
check('effective state unchanged before deadline', lead_effective_state($open(), $now) === 'OPEN_FOR_OFFERS');

// Cancel rules.
check('owner may cancel an open lead', lead_cancel_allowed($open(), 7, $now));
check('stranger may not cancel', !lead_cancel_allowed($open(), 8, $now));
check('stranger gets 403', lead_cancel_error($open(), 8, $now)['status'] === 403
    && lead_cancel_error($open(), 8, $now)['errorCode'] === 'OWNERSHIP_FORBIDDEN');
check('anonymous may not cancel', !lead_cancel_allowed($open(), 0, $now));
check('accepted offer blocks cancel with 409', lead_cancel_error($open(['accepted_offer_id' => 5]), 7, $now)['status'] === 409
    && lead_cancel_error($open(['accepted_offer_id' => 5]), 7, $now)['errorCode'] === 'LEAD_HAS_ACCEPTED_OFFER');
check('OFFER_ACCEPTED state blocks cancel', lead_cancel_error($open(['state' => 'OFFER_ACCEPTED']), 7, $now)['status'] === 409);
check('already cancelled is 409', lead_cancel_error($open(['state' => 'CANCELLED']), 7, $now)['errorCode'] === 'LEAD_NOT_OPEN'
    && str_contains(lead_cancel_error($open(['state' => 'CANCELLED']), 7, $now)['message'], 'zaten'));
check('expired lead cannot be cancelled', lead_cancel_error($open(), 7, new DateTimeImmutable('2027-01-01', $utc))['status'] === 409);
check('draft can be dropped too (never published, nothing to notify)', lead_cancel_allowed($open(['state' => 'DRAFT']), 7, $now));

// Photo limits.
$limits = lead_photo_limits();
check('max 5 photos', $limits['max'] === 5);
check('8 MB limit', $limits['maxBytes'] === 8 * 1024 * 1024);
check('jpeg/png/webp only', $limits['mimes'] === ['image/jpeg', 'image/png', 'image/webp']);
check('5th photo allowed', lead_photo_error(4, 1000, 'image/jpeg') === null);
check('6th photo refused with 409', lead_photo_error(5, 1000, 'image/jpeg')['status'] === 409
    && lead_photo_error(5, 1000, 'image/jpeg')['errorCode'] === 'LEAD_PHOTO_LIMIT');
check('oversize refused', lead_photo_error(0, 8 * 1024 * 1024 + 1, 'image/png')['errorCode'] === 'LEAD_PHOTO_TOO_LARGE');
check('exact limit allowed', lead_photo_error(0, 8 * 1024 * 1024, 'image/png') === null);
check('empty file refused', lead_photo_error(0, 0, 'image/png') !== null);
check('pdf refused', lead_photo_error(0, 1000, 'application/pdf')['errorCode'] === 'LEAD_PHOTO_TYPE');
check('webp allowed, case-insensitive', lead_photo_error(0, 1000, 'IMAGE/WEBP') === null);
check('limit message names the count', str_contains(lead_photo_error(5, 1, 'image/jpeg')['message'], '5'));

// Photo URLs.
putenv('PUBLIC_BASE_URL=https://cdn.example.com');
$name = str_repeat('a', 32) . '.jpg';
check('photo url is the access-checked endpoint', lead_photo_url($name) === 'https://cdn.example.com/api/media.php?doc=' . $name);
check('rejects php name', lead_photo_url(str_repeat('a', 32) . '.php') === null);
check('rejects pdf name', lead_photo_url(str_repeat('a', 32) . '.pdf') === null);
check('rejects traversal', lead_photo_url('../x.jpg') === null);
check('rejects null', lead_photo_url(null) === null);

$map = lead_photo_map([
    ['lead_id' => 1, 'stored_filename' => str_repeat('b', 32) . '.png'],
    ['lead_id' => 1, 'stored_filename' => str_repeat('c', 32) . '.webp'],
    ['lead_id' => 2, 'stored_filename' => 'evil.php'],
    ['lead_id' => 0, 'stored_filename' => str_repeat('d', 32) . '.jpg'],
]);
check('photos grouped by lead in order', count($map[1]) === 2 && str_ends_with($map[1][0], '.png') && str_ends_with($map[1][1], '.webp'));
check('bad names and lead 0 dropped', !isset($map[2]) && !isset($map[0]));
check('empty rows give empty map', lead_photo_map([]) === []);

// Cancellation tells the pros whose offers were pending.
$n = marketplace_notification('LEAD_CANCELLED', ['leadId' => 42, 'leadTitle' => 'Pano yenileme']);
check('LEAD_CANCELLED is a marketplace event', in_array('LEAD_CANCELLED', USTANOMI_MARKETPLACE_EVENTS, true));
check('cancel notification names the lead', str_contains($n['body'], 'Pano yenileme') && str_contains($n['body'], 'iptal'));
check('cancel notification sends pros to requests', $n['deepLink'] === '/requests' && notification_route_known($n['deepLink']));
check('cancel notification type is storable', in_array($n['type'], USTANOMI_NOTIF_TYPES, true));
check('actor is never notified', marketplace_recipients([7, 9, 9, 0], 7) === [9]);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
