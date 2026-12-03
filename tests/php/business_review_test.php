<?php
declare(strict_types=1);

// Business profile review: decision table and endpoint wiring (no DB).
// php tests/php/business_review_test.php   (DB/HTTP: tests/php_db/business_admin_test.php)

require_once __DIR__ . '/../../includes/business_profile.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}

$t = business_decision_target('verify', 'PENDING');
check('PENDING -> verify -> VERIFIED', $t['ok'] && $t['to'] === 'VERIFIED' && $t['same'] === false);
check('repeat verify on VERIFIED is a no-op', business_decision_target('verify', 'VERIFIED') === ['ok' => true, 'to' => 'VERIFIED', 'same' => true]);
check('REJECTED cannot be verified directly', business_decision_target('verify', 'REJECTED')['error'] === 'INVALID_TRANSITION');
check('PENDING cannot be disabled', business_decision_target('disable', 'PENDING')['error'] === 'INVALID_TRANSITION');
check('VERIFIED -> disable -> DISABLED', business_decision_target('disable', 'VERIFIED')['to'] === 'DISABLED');
check('DISABLED -> reopen -> PENDING', business_decision_target('reopen', 'DISABLED')['to'] === 'PENDING');
check('unknown decision', business_decision_target('make_verified', 'PENDING')['error'] === 'INVALID_DECISION');
check('a client "verified" flag is not a decision', business_decision_target('verified', 'PENDING')['ok'] === false);
check('decisions offered from PENDING', business_decisions_from('PENDING') === ['verify', 'needs_info', 'reject']);
check('decisions offered from VERIFIED', business_decisions_from('VERIFIED') === ['disable']);
check('every target is a known status', array_diff(array_column(USTANOMI_BUSINESS_DECISIONS, 'to'), USTANOMI_BUSINESS_STATUSES) === []);
check('only verify may skip the reason', array_keys(array_filter(USTANOMI_BUSINESS_DECISIONS, static fn(array $d): bool => !$d['reason'])) === ['verify']);

$api = (string)file_get_contents(__DIR__ . '/../../api/admin/business.php');
check('list/detail need business.view', substr_count($api, "require_admin_permission('business.view')") === 2);
check('writes need business.decide and the admin CSRF header', str_contains($api, "require_admin_permission('business.decide');\nrequire_admin_csrf(\$admin);") || str_contains($api, "require_admin_permission('business.decide');\r\nrequire_admin_csrf(\$admin);"));
check('status never comes from the client', !str_contains($api, "\$payload['status']") && !str_contains($api, "\$payload['verified']"));
// Line endings differ between a Windows checkout and CI; compare on LF.
$rev = str_replace("\r\n", "\n", (string)file_get_contents(__DIR__ . '/../../includes/business_review.php'));
check('row is locked, version checked, audit in the same transaction', str_contains($rev, 'FOR UPDATE') && str_contains($rev, "'STALE'")
    && strpos($rev, 'admin_audit($admin') < strpos($rev, '$pdo->commit();' . "\n" . '        return [\'status\' => $to'));
check('admins cannot decide their own business', substr_count($rev, 'admin_assert_not_party($admin, [$userId])') === 2);
$pol = json_decode((string)file_get_contents(__DIR__ . '/../../includes/admin-rbac-policy.json'), true);
check('RBAC: SUPPORT and FINANCE cannot decide', !in_array('SUPPORT', $pol['permissions']['business.decide'], true) && !in_array('FINANCE', $pol['permissions']['business.decide'], true));
$cli = (string)file_get_contents(__DIR__ . '/../../scripts/set-business-profile.php');
check('CLI goes through the same decision function', str_contains($cli, "business_apply_decision(\$pdo, \$cli, \$uid, 'verify'"));
$mig = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_14_business_profile_review.sql');
check('migration keeps earlier verified rows verified, brand stays draft', str_contains($mig, "SET review_status = 'VERIFIED' WHERE verified_at IS NOT NULL") && !str_contains($mig, 'brand_mark_approved = 1'));

$ht = (string)file_get_contents(__DIR__ . '/../../.htaccess');
$allow = strpos($ht, 'RewriteRule ^includes/admin-rbac-policy\.json$ - [L]');
$deny  = strpos($ht, 'RewriteRule ^(includes|');
check('.htaccess: one exact policy file is allowed, before the includes/ deny', $allow !== false && $deny !== false && $allow < $deny
    && substr_count($ht, 'RewriteRule ^includes/') === 1);
check('.htaccess: includes/ deny is case-insensitive', str_contains($ht, '|\.agents)(/|$) - [F,L,NC]'));
$policy = (string)file_get_contents(__DIR__ . '/../../includes/admin-rbac-policy.json');
check('policy file holds no secrets', preg_match('/secret|password|token|key"|dsn|DB_/i', $policy) === 0);

exit($failures === 0 ? 0 : 1);
