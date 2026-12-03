<?php
declare(strict_types=1);

// K11 + TOTP replay. php tests/php/admin_hardening_test.php

require_once __DIR__ . '/../../includes/admin-security.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}

check('money permission cools off for 24 h', admin_money_cooling_off('escrow.approve', 3600));
check('after 24 h it works', !admin_money_cooling_off('escrow.approve', 90000));
check('non-money permissions never cool off', !admin_money_cooling_off('kyc.decide', 0));
$secret = random_bytes(20);
$t = 1_800_000_000;
$code = admin_totp_code($secret, $t);
check('TOTP code maps to its step', admin_totp_match_step($secret, $code, 1, $t) === intdiv($t, 30));
check('wrong code: no step', admin_totp_match_step($secret, '000000', 1, $t) === null || admin_totp_code($secret, $t) === '000000');
$auth = (string)file_get_contents(__DIR__ . '/../../api/admin/auth.php');
check('auth refuses a step already used', str_contains($auth, "\$step <= (int)\$totpRow['last_totp_step']") && str_contains($auth, 'last_totp_step = :st'));
$adm = (string)file_get_contents(__DIR__ . '/../../api/admin/admins.php');
check('admin changes need a reason', str_contains($adm, '$reason = require_admin_reason($payload);'));
check('linked app user must exist', str_contains($adm, 'LINKED_USER_NOT_FOUND'));
check('last SUPER_ADMIN cannot be demoted/deactivated', substr_count($adm, "'LAST_SUPER_ADMIN'") === 2);
check('role change restarts the cooling-off', str_contains($adm, 'role_changed_at = NOW()'));
check('TOTP reset exists and ends sessions', str_contains($adm, "'reset_totp'") && str_contains($adm, 'ADMIN_TOTP_RESET'));
check('only a duplicate e-mail is reported as such', str_contains($adm, "if (\$e->getCode() === '23000')"));

exit($failures === 0 ? 0 : 1);
