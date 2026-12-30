<?php
declare(strict_types=1);

// Run: php tests/php/suspension_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/suspension.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// Decision: only the flag counts, as int or numeric string from PDO.
check('flag 1 is suspended', user_is_suspended(['is_suspended' => 1]));
check('flag "1" is suspended', user_is_suspended(['is_suspended' => '1']));
check('flag 0 is not', !user_is_suspended(['is_suspended' => 0]));
check('missing column is not', !user_is_suspended(['id' => 3]));
check('reason alone does not suspend', !user_is_suspended(['is_suspended' => 0, 'suspended_reason' => 'x']));

// Payload: the mobile client switches on errorCode; the message is the admin's reason.
$p = suspended_payload('Sahte ilan paylaşımı');
check('status error', $p['status'] === 'error');
check('success false', $p['success'] === false);
check('errorCode', $p['errorCode'] === 'ACCOUNT_SUSPENDED');
check('legacy error key', $p['error'] === 'ACCOUNT_SUSPENDED');
check('reason as message', $p['message'] === 'Sahte ilan paylaşımı');
check('default message when null', suspended_payload(null)['message'] === 'Hesabınız askıya alındı.');
check('default message when blank', suspended_payload('   ')['message'] === 'Hesabınız askıya alındı.');
check('message capped at 500', mb_strlen(suspended_payload(str_repeat('ğ', 600))['message']) === 500);
check('payload is JSON-safe', json_encode($p, JSON_UNESCAPED_UNICODE) !== false);

// SQL fragment for listings without a users join.
$sql = suspended_author_filter_sql('t.pro_user_id');
check('filter references column', str_contains($sql, 'su.id = t.pro_user_id'));
check('filter checks flag', str_contains($sql, 'su.is_suspended = 1'));
check('filter is a NOT EXISTS', str_starts_with($sql, 'NOT EXISTS ('));
check('bare column accepted', str_contains(suspended_author_filter_sql('pro_user_id'), 'su.id = pro_user_id'));
$threw = false;
try {
    suspended_author_filter_sql('1; DROP TABLE users');
} catch (InvalidArgumentException) {
    $threw = true;
}
check('rejects injected column', $threw);

// No session: destroying is a no-op instead of a warning.
destroy_current_session();
check('destroy without session is silent', session_status() !== PHP_SESSION_ACTIVE);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
