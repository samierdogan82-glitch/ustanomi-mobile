<?php
declare(strict_types=1);

// Run: php tests/php/messaging_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/messaging.php';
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

$H = USTANOMI_DM_HIDDEN;
$hides = static fn(string $in): bool => !preg_match('/\d{4}/', str_replace($H, '', dm_mask_contact_info($in)))
    && str_contains(dm_mask_contact_info($in), $H);

// Phone numbers, including the usual tricks to dodge a filter.
check('plain mobile', $hides('Beni ara 05321234567'));
check('+90 with spaces', $hides('+90 532 123 45 67'));
check('dashes and dots', $hides('0532-123.45.67'));
check('spaced digits', $hides('0 5 3 2 1 2 3 4 5 6 7'));
check('parentheses', $hides('(0532) 123 45 67'));
check('landline', $hides('Ofis: 0212 555 44 33'));

// IBAN and e-mail.
check('IBAN compact', $hides('TR330006100519786457841326'));
check('IBAN spaced', $hides('TR33 0006 1005 1978 6457 8413 26'));
check('email', str_contains(dm_mask_contact_info('yaz bana ali.usta@gmail.com'), $H)
    && !str_contains(dm_mask_contact_info('yaz bana ali.usta@gmail.com'), '@gmail'));

// Normal talk is untouched: prices, dates, short numbers.
$normal = 'Yarın 14:30 gelirim, işçilik 1.500 TL, 3 oda 120 m2.';
check('normal message untouched', dm_mask_contact_info($normal) === $normal);

// Thread codes.
check('thread code orders ids', dm_thread_code(9, 4) === 'DM-4-9' && dm_thread_code(4, 9) === 'DM-4-9');
check('participants parsed', dm_thread_participants('DM-4-9') === [4, 9]);
check('rejects reversed ids', dm_thread_participants('DM-9-4') === null);
check('rejects same ids', dm_thread_participants('DM-4-4') === null);
check('rejects junk', dm_thread_participants("DM-1-2' OR '1'='1") === null);

// Body validation.
try {
    normalize_dm_body("  \x07 ");
    check('rejects empty body', false);
} catch (InvalidArgumentException) {
    check('rejects empty body', true);
}
check('keeps newlines, strips control chars', normalize_dm_body("Merhaba\x07\nusta") === "Merhaba\nusta");
check('preview trims and shortens', dm_preview(str_repeat('a ', 100), 10) === 'a a a a a…');

// Notification deep links stay inside the app.
check('in-app link ok', notification_deep_link_ok('/messages/DM-4-9'));
check('external link refused', !notification_deep_link_ok('https://evil.example/x'));
check('protocol-relative refused', !notification_deep_link_ok('//evil.example'));
check('reveal states are escrow-held states', !in_array('PENDING_PAYMENT', USTANOMI_CONTACT_REVEAL_STATES, true));

// --- Muted threads and the inbox badge ---
check('badge counts main-box unread', dm_badge_unread([['isRequest' => false, 'muted' => false, 'unread' => 3], ['isRequest' => false, 'muted' => false, 'unread' => 2]]) === 5);
check('muted thread does not count in the badge', dm_badge_unread([['isRequest' => false, 'muted' => true, 'unread' => 9], ['isRequest' => false, 'muted' => false, 'unread' => 1]]) === 1);
check('request does not count in the badge', dm_badge_unread([['isRequest' => true, 'muted' => false, 'unread' => 4]]) === 0);
check('empty inbox badge is 0', dm_badge_unread([]) === 0);
check('thread without a muted key counts (older rows)', dm_badge_unread([['isRequest' => false, 'unread' => 2]]) === 2);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
