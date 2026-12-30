<?php
declare(strict_types=1);

// Run: php tests/php/review_phone_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/otp-login.php';
require_once __DIR__ . '/../../includes/social.php';
require_once __DIR__ . '/../../includes/reviews.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$phones = '+905550000001, +905550000002 ,,+1 650 555 0100';

// Allow-list parsing.
check('parses comma list to digits', review_phones($phones) === ['905550000001', '905550000002', '16505550100']);
check('empty list matches nobody', review_phones('') === [] && !is_review_phone('+905550000001', ''));
check('garbage entries dropped', review_phones('abc, 12') === []);
check('duplicates collapsed', review_phones('+905550000001,+905550000001') === ['905550000001']);

// Membership tolerates formatting differences.
check('e164 phone matches', is_review_phone('+905550000001', $phones));
check('national 05xx form matches', is_review_phone('05550000001', $phones));
check('bare 5xx form matches', is_review_phone('5550000002', $phones));
check('spaced form matches', is_review_phone('+90 555 000 00 01', $phones));
check('other phone rejected', !is_review_phone('+905551111111', $phones));
check('empty phone rejected', !is_review_phone('', $phones));
check('explicit empty env ignores getenv', !is_review_phone('+905550000001', ''));

// Fixed code validation.
check('six digit code accepted', review_otp_code('246810') === '246810');
check('padded code trimmed', review_otp_code(' 246810 ') === '246810');
check('short code rejected', review_otp_code('1234') === null);
check('non-digit code rejected', review_otp_code('24681a') === null);
check('empty code rejected', review_otp_code('') === null);

// send_otp side: fixed code only for allow-listed phones with a valid code.
check('review phone gets fixed code', review_otp_for('+905550000001', $phones, '246810') === '246810');
check('normal phone gets null', review_otp_for('+905551111111', $phones, '246810') === null);
check('review phone without code gets null', review_otp_for('+905550000001', $phones, '') === null);
check('review phone with bad code gets null', review_otp_for('+905550000001', $phones, '12') === null);

// verify_otp side.
check('review login accepted', review_login_allowed('+905550000001', '246810', $phones, '246810'));
check('review login trims code', review_login_allowed('05550000001', ' 246810', $phones, '246810'));
check('wrong code refused', !review_login_allowed('+905550000001', '000000', $phones, '246810'));
check('fixed code refused for other phone', !review_login_allowed('+905551111111', '246810', $phones, '246810'));
check('refused when code unset', !review_login_allowed('+905550000001', '246810', $phones, ''));
check('refused when list empty', !review_login_allowed('+905550000001', '246810', '', '246810'));

// The endpoints must never write the code to the audit log.
$send   = (string)file_get_contents(__DIR__ . '/../../api/send_otp.php');
$verify = (string)file_get_contents(__DIR__ . '/../../api/verify_otp.php');
check('send_otp uses the helper', str_contains($send, 'review_otp_for('));
check('verify_otp uses the helper', str_contains($verify, 'review_login_allowed('));
check('send_otp never logs the code', preg_match('/log_security_audit\([^;]*\$(otpCode|reviewCode)/', $send) === 0);
check('verify_otp never logs the code', preg_match('/log_security_audit\([^;]*\$otp\b/', $verify) === 0);

// --- #98 Turkish phone masking in comments & reviews -------------------------
check('masks contiguous 05xx mobile', mask_phone_numbers('Beni 05321234567 arayın') === 'Beni 0532123**** arayın');
check('masks +90 spaced mobile', mask_phone_numbers('Numaram +90 532 123 45 67 yazın') === 'Numaram 0532123**** yazın');
check('masks 0090 mobile', mask_phone_numbers('Tel: 0090 544 987 65 43') === 'Tel: 0544987****');
check('masks parenthesized and dashed 0(5xx) mobile', mask_phone_numbers('Ulaşım: 0(532) 123-45-67 hemen') === 'Ulaşım: 0532123**** hemen');
check('masks bare spaced 5xx mobile', mask_phone_numbers('WhatsApp 535 222 33 44 buradan') === 'WhatsApp 0535222**** buradan');
check('masks landline 0212 / 0312 format', mask_phone_numbers('Ofis 0212 345 67 89 sabit') === 'Ofis 0212345**** sabit');
check('preserves dates, prices, kurus and short numbers',
    mask_phone_numbers('Tarih 2026-12-06, saat 14:30, fiyat 12.500,00 TL veya 150000 TL, kod 123456') ===
    'Tarih 2026-12-06, saat 14:30, fiyat 12.500,00 TL veya 150000 TL, kod 123456');
check('preserves 11+ digit order/iban sequences without false slice',
    mask_phone_numbers('Sipariş 12345678901234 no') === 'Sipariş 12345678901234 no');

// Wired into social comments (write + read).
$normComment = normalize_comment_body('Usta süper +90 532 111 22 33 arayın');
check('normalize_comment_body masks phone before DB insert', $normComment === 'Usta süper 0532111**** arayın');
$cRow = comment_row([
    'id' => 10,
    'parent_comment_id' => null,
    'full_name' => 'Ali Veli',
    'handle' => 'ali_usta',
    'user_id' => 5,
    'body' => 'Eski yorum 0(555) 444-33-22 numaram',
    'created_at' => '2026-12-06 10:00:00',
], 0);
check('comment_row masks legacy unmasked phones on read', $cRow['body'] === 'Eski yorum 0555444**** numaram');

// Wired into reviews (create/update + pro reply + read).
$revPayload = validate_review_payload(5, 'Çok memnun kaldım 0533 777 88 99 numaram');
check('validate_review_payload masks phone in review comment',
    $revPayload['errors'] === [] && $revPayload['comment'] === 'Çok memnun kaldım 0533777**** numaram');
$repPayload = validate_review_reply('Teşekkürler, +90 (532) 654 32 10 hattımızdan ulaşın');
check('validate_review_reply masks phone in pro reply',
    $repPayload['errors'] === [] && $repPayload['reply'] === 'Teşekkürler, 0532654**** hattımızdan ulaşın');
$rRow = review_row([
    'id' => 4,
    'service_request_id' => 9,
    'reviewer_user_id' => 7,
    'pro_user_id' => 12,
    'reviewer_name' => 'Mehmet Kaya',
    'stars' => 5,
    'comment' => 'Eski değerlendirme 542 111 22 33 tel',
    'reply' => 'Yanıt 0216 444 55 66 ofis',
    'replied_at' => '2026-12-06 11:00:00',
    'created_at' => '2026-12-06 10:00:00',
], 0);
check('review_row masks legacy phones in both comment and reply',
    $rRow['comment'] === 'Eski değerlendirme 0542111**** tel'
    && $rRow['reply'] === 'Yanıt 0216444**** ofis');

$socialApi  = (string)file_get_contents(__DIR__ . '/../../api/social.php');
$reviewsApi = (string)file_get_contents(__DIR__ . '/../../api/reviews.php');
check('api/social.php routes comments through normalize_comment_body and comment_row',
    str_contains($socialApi, 'normalize_comment_body(') && substr_count($socialApi, 'comment_row(') >= 3);
check('api/reviews.php routes create/update/reply through validate_review_payload, validate_review_reply and review_row',
    substr_count($reviewsApi, 'validate_review_payload(') >= 2
    && str_contains($reviewsApi, 'validate_review_reply(')
    && substr_count($reviewsApi, 'review_row(') >= 3);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
