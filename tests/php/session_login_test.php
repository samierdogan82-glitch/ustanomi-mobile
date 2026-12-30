<?php
declare(strict_types=1);

// Run: php tests/php/session_login_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/rate-limit.php';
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

// Rate-limit subjects: a signed-in user is limited by id, anonymous by IP.
check('user subject', rate_limit_subject(42, '1.2.3.4') === 'u:42');
check('ipv4 subject', rate_limit_subject(null, '1.2.3.4') === 'ip:1.2.3.4');
check('ipv6 collapsed to /64', rate_limit_subject(null, '2001:db8:abcd:12::1') === rate_limit_subject(null, '2001:db8:abcd:12::ffff'));
check('different /64 differ', rate_limit_subject(null, '2001:db8:abcd:12::1') !== rate_limit_subject(null, '2001:db8:abcd:13::1'));
check('empty ip handled', rate_limit_subject(0, '') === 'ip:unknown');

// Fixed windows.
check('window start aligned', rate_limit_window_start(1000, 300) === 900);
check('same window within period', rate_limit_window_start(1199, 300) === rate_limit_window_start(1000, 300));
check('next window after period', rate_limit_window_start(1200, 300) === 1200);
check('window of 0 seconds does not divide by zero', rate_limit_window_start(77, 0) === 77);

// Client IP: X-Forwarded-For only when TRUST_PROXY=1.
putenv('TRUST_PROXY');
check('ignores XFF by default', rate_limit_client_ip(['REMOTE_ADDR' => '9.9.9.9', 'HTTP_X_FORWARDED_FOR' => '1.1.1.1']) === '9.9.9.9');
putenv('TRUST_PROXY=1');
check('uses first XFF hop behind proxy', rate_limit_client_ip(['REMOTE_ADDR' => '9.9.9.9', 'HTTP_X_FORWARDED_FOR' => '1.1.1.1, 2.2.2.2']) === '1.1.1.1');
check('rejects garbage XFF', rate_limit_client_ip(['REMOTE_ADDR' => '9.9.9.9', 'HTTP_X_FORWARDED_FOR' => 'evil']) === '9.9.9.9');
putenv('TRUST_PROXY');

// Phone sign-in helpers.
foreach (['+90 532 123 45 67', '0532 123 45 67', '5321234567', '905321234567'] as $in) {
    check("e164 from '$in'", phone_e164($in) === '+905321234567');
}
check('placeholder email is deterministic', phone_placeholder_email('0532 123 45 67') === '905321234567@phone.ustanomi.invalid');
check('display name uses last 4', phone_display_name('+905321234567') === 'Müşteri 4567');
check('unusable hash verifies nothing obvious', !password_verify('', unusable_password_hash()) && !password_verify('123456', unusable_password_hash()));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
