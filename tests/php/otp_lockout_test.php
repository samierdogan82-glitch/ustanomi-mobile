<?php
declare(strict_types=1);

// Run: php tests/php/otp_lockout_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/sms/otp_rate_limit.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Verify-attempt lockout (api/verify_otp.php) ---
for ($i = 1; $i < OTP_VERIFY_MAX_ATTEMPTS; $i++) {
    check("attempt $i does not lock yet", !otp_verify_attempts_exceeded($i));
}
check('attempt at the threshold locks', otp_verify_attempts_exceeded(OTP_VERIFY_MAX_ATTEMPTS));
check('attempt past the threshold still locks', otp_verify_attempts_exceeded(OTP_VERIFY_MAX_ATTEMPTS + 1));
check('threshold is a sane positive number', OTP_VERIFY_MAX_ATTEMPTS >= 3 && OTP_VERIFY_MAX_ATTEMPTS <= 10);

// --- Phone-keyed send limit window (api/send_otp.php) ---
check('send limit is a sane positive number', OTP_PHONE_SEND_MAX >= 3 && OTP_PHONE_SEND_MAX <= 10);
check('send window is at least the IP-keyed window (300s)', OTP_PHONE_SEND_WINDOW_SECONDS >= 300);
$start = rate_limit_window_start(1_700_000_123, OTP_PHONE_SEND_WINDOW_SECONDS);
check('window_start aligns to the configured window', $start % OTP_PHONE_SEND_WINDOW_SECONDS === 0);
check('window_start never lands after now', $start <= 1_700_000_123);

// --- Both endpoints must wire the new limits and attempt counter in ---
$send   = (string)file_get_contents(__DIR__ . '/../../api/send_otp.php');
$verify = (string)file_get_contents(__DIR__ . '/../../api/verify_otp.php');
check('send_otp checks the phone-keyed limit', str_contains($send, 'otp_phone_send_hit('));
check('send_otp responds OTP_PHONE_LOCKED when exceeded', str_contains($send, 'OTP_PHONE_LOCKED'));
check('verify_otp tracks the attempt counter', str_contains($verify, "\$_SESSION['_pending_otp']['attempts']"));
check('verify_otp responds OTP_LOCKED when exceeded', str_contains($verify, 'OTP_LOCKED'));
check('verify_otp never logs the code (still true after the lockout change)', preg_match('/log_security_audit\([^;]*\$otp\b/', $verify) === 0);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
