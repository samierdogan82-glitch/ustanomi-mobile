<?php

declare(strict_types=1);

// Run: php tests/php/auth_sessions_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/auth-sessions.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Tokens ---
$t = auth_token_new();
check('token is 64 hex', auth_token_valid_format($t));
check('tokens are random', $t !== auth_token_new());
check('hash is sha256 of the token', auth_token_hash($t) === hash('sha256', $t) && auth_token_hash($t) !== $t);
check('malformed tokens rejected', !auth_token_valid_format('') && !auth_token_valid_format(strtoupper($t)) && !auth_token_valid_format($t . 'a') && !auth_token_valid_format("' OR 1=1 --"));

// --- Device label ---
check('device label keeps a readable UA', auth_device_label(['HTTP_USER_AGENT' => 'Dart/3.14 (dart:io)']) === 'Dart/3.14 (dart:io)');
check('device label strips markup and caps length', auth_device_label(['HTTP_USER_AGENT' => '<script>' . str_repeat('a', 200)]) === mb_substr('script' . str_repeat('a', 200), 0, 80));
check('no UA -> empty label', auth_device_label([]) === '');

// --- Refresh decision ---
$now = strtotime('2026-12-01 12:00:00 UTC');
$live = ['expires_at' => '2026-12-31 12:00:00', 'revoked_at' => null, 'revoked_reason' => null];
$user = ['is_active' => 1, 'is_suspended' => 0];
$d = 'auth_refresh_decision';
check('live token rotates', $d($live, $user, $now) === 'ROTATE');
check('unknown token invalid', $d(null, null, $now) === 'INVALID');
check('expired token', $d(['expires_at' => '2026-12-01 11:59:59'] + $live, $user, $now) === 'EXPIRED');
check('expiry exactly now counts as expired', $d(['expires_at' => '2026-12-01 12:00:00'] + $live, $user, $now) === 'EXPIRED');
check('logged-out token invalid', $d(['revoked_at' => '2026-11-30 10:00:00', 'revoked_reason' => 'LOGOUT'] + $live, $user, $now) === 'INVALID');
check('rotated a moment ago -> race (app parallel refresh)', $d(['revoked_at' => '2026-12-01 11:59:45', 'revoked_reason' => 'ROTATED'] + $live, $user, $now) === 'RACE');
check('rotated long ago -> reused (theft)', $d(['revoked_at' => '2026-12-01 11:58:00', 'revoked_reason' => 'ROTATED'] + $live, $user, $now) === 'REUSED');
check('inactive user', $d($live, ['is_active' => 0, 'is_suspended' => 0], $now) === 'INACTIVE');
check('missing user', $d($live, null, $now) === 'INACTIVE');
check('suspended user', $d($live, ['is_active' => 1, 'is_suspended' => 1], $now) === 'SUSPENDED');
check('ttl is 30 days', AUTH_SESSION_TTL_DAYS === 30);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
