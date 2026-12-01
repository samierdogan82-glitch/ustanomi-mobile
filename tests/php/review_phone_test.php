<?php
declare(strict_types=1);

// Run: php tests/php/review_phone_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/otp-login.php';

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

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
