<?php

declare(strict_types=1);

// Run: php tests/php/sms_fallback_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/notifications.php';
require_once __DIR__ . '/../../includes/sms-fallback.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Off by default ---
putenv('USTANOMI_SMS_FALLBACK');
check('disabled without the env switch', sms_fallback_enabled() === false);
putenv('USTANOMI_SMS_FALLBACK=true');
check('only exactly "1" enables it', sms_fallback_enabled() === false);
putenv('USTANOMI_SMS_FALLBACK=1');
check('enabled with 1', sms_fallback_enabled() === true);
putenv('USTANOMI_SMS_FALLBACK');

// --- Which events ---
foreach (['NEW_OFFER', 'OFFER_ACCEPTED', 'JOB_APPROVED', 'JOB_DISPUTED', 'JOB_RESOLVED', 'PAYOUT_SENT'] as $e) {
    check("$e is sms eligible", sms_event_eligible($e));
    check("$e is a known marketplace event", in_array($e, USTANOMI_MARKETPLACE_EVENTS, true));
}
foreach (['OFFER_REJECTED', 'LEAD_CANCELLED', 'NEW_LEAD_FOR_YOU', 'JOB_STARTED', 'KYC_APPROVED', 'NEW_LIKE', 'NEW_MESSAGE', 'NEW_FOLLOWER'] as $e) {
    check("$e never becomes an sms", !sms_event_eligible($e));
}

// --- Text: one GSM-7 segment, no Turkish letters, title only ---
$t = sms_fallback_text('Teklifin kabul edildi');
check('text wraps the title', $t === 'Ustanomi: Teklifin kabul edildi. Ayrinti uygulamada.');
$tr = sms_fallback_text('Hakedişin bankaya gönderildi');
check('turkish letters transliterated', $tr === 'Ustanomi: Hakedisin bankaya gonderildi. Ayrinti uygulamada.');
check('ascii only', preg_match('/^[\x20-\x7E]+$/', sms_fallback_text('İş çöğüş ŞÖÜ 🚀 tamam')) === 1);
check('fits one segment (160)', strlen(sms_fallback_text(str_repeat('çok uzun başlık ', 20))) <= 160);
check('empty title still says something', sms_fallback_text('  ') === 'Ustanomi: Yeni bildiriminiz var. Ayrinti uygulamada.');
foreach (USTANOMI_SMS_EVENTS as $e) {
    $n = marketplace_notification($e, ['leadTitle' => 'Mutfak', 'priceKurus' => 165000, 'customerName' => 'Ayşe Yılmaz', 'proName' => 'Ali Usta']);
    $sms = sms_fallback_text($n['title']);
    check("$e sms has no amount or person name", !str_contains($sms, '1.650') && !str_contains($sms, 'Ayse') && !str_contains($sms, 'Ali Usta'));
}

// --- Phone ---
check('turkish mobile ok', sms_fallback_phone_ok('+905321234567'));
check('landline / foreign / raw rejected', !sms_fallback_phone_ok('+902121234567') && !sms_fallback_phone_ok('+15551234567') && !sms_fallback_phone_ok('05321234567') && !sms_fallback_phone_ok(''));

// --- Decision ---
$now = 1_800_000_000;
$n = ['is_read' => 0, 'created' => $now - 11 * 60];
$u = ['is_active' => 1, 'is_suspended' => 0, 'sms_fallback' => 1, 'phone' => '+905321234567'];
$d = 'sms_fallback_decision';
check('unread after the delay -> SEND', $d($n, $u, 0, false, $now) === 'SEND');
check('before the delay -> WAIT', $d(['created' => $now - 9 * 60] + $n, $u, 0, false, $now) === 'WAIT');
check('read -> SKIP_READ (even before the delay)', $d(['is_read' => 1, 'created' => $now - 60] + $n, $u, 0, false, $now) === 'SKIP_READ');
check('older than a day -> SKIP_STALE', $d(['created' => $now - 25 * 3600] + $n, $u, 0, false, $now) === 'SKIP_STALE');
check('user gone -> SKIP_USER', $d($n, null, 0, false, $now) === 'SKIP_USER');
check('suspended -> SKIP_USER', $d($n, ['is_suspended' => 1] + $u, 0, false, $now) === 'SKIP_USER');
check('inactive -> SKIP_USER', $d($n, ['is_active' => 0] + $u, 0, false, $now) === 'SKIP_USER');
check('opted out -> SKIP_OPTOUT', $d($n, ['sms_fallback' => 0] + $u, 0, false, $now) === 'SKIP_OPTOUT');
check('bad phone -> SKIP_PHONE', $d($n, ['phone' => 'x'] + $u, 0, false, $now) === 'SKIP_PHONE');
check('third sms today still goes', $d($n, $u, 2, false, $now) === 'SEND');
check('daily limit reached -> SKIP_QUOTA', $d($n, $u, 3, false, $now) === 'SKIP_QUOTA');
check('same notification already texted -> SKIP_DUPLICATE', $d($n, $u, 0, true, $now) === 'SKIP_DUPLICATE');
check('opted-out user is settled at once, not kept waiting', $d(['created' => $now - 60] + $n, ['sms_fallback' => 0] + $u, 0, false, $now) === 'SKIP_OPTOUT');
check('limits as agreed (10 min, 3 a day)', SMS_FALLBACK_DELAY_MINUTES === 10 && SMS_FALLBACK_DAILY_LIMIT === 3);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
