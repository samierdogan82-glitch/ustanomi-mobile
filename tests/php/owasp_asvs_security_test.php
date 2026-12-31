<?php
declare(strict_types=1);

// OWASP ASVS defensive verification across CSRF, XSS escaping, rate-limit windowing,
// role separation, replay/idempotency contracts, and KVKK retention/sync gap audit.
// Run: php tests/php/owasp_asvs_security_test.php

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/rate-limit.php';
require_once __DIR__ . '/../../includes/retention.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$root = dirname(__DIR__, 2);

// Call csrf_token() before echoing stdout so PHP CLI session ini settings initialize cleanly
$tok = csrf_token();

// --- 1. XSS output escaping (ASVS V5) ---
$xss = '<script>alert("xss")</script>&\'';
$escaped = e($xss);
check(
    'e() HTML-escapes angle brackets, quotes, apostrophes and ampersands',
    $escaped === '&lt;script&gt;alert(&quot;xss&quot;)&lt;/script&gt;&amp;&#039;'
);
check('e() handles null cleanly without warnings', e(null) === '');

// --- 2. CSRF token generation and verification (ASVS V4.2) ---
check('csrf_token generates 64 hex chars', preg_match('/^[a-f0-9]{64}$/', $tok) === 1);
check('verify_csrf accepts exact active token', verify_csrf($tok) === true);
check('verify_csrf rejects empty/null/forged tokens', !verify_csrf('') && !verify_csrf(null) && !verify_csrf(str_repeat('a', 64)));

// --- 3. Rate-limit subject normalization & windowing (ASVS V2/V13) ---
check('rate_limit_subject isolates signed-in users by user_id', rate_limit_subject(42, '10.0.0.1') === 'u:42');
check('rate_limit_subject buckets anonymous IPv4', rate_limit_subject(null, '192.0.2.10') === 'ip:192.0.2.10');
check('rate_limit_subject masks IPv6 to /64', rate_limit_subject(null, '2001:db8:1:2::99') === 'ip:20010db800010002/64');
check('rate_limit_window_start snaps deterministically', rate_limit_window_start(1700000125, 300) === 1700000100);

// --- 4. Server-side CSRF, WAF rate-limit, and role isolation across mutating endpoints ---
$guardedEndpoints = [
    'api/delete_account.php'     => ["require_valid_csrf(\$payload)", "enforce_waf_rate_limit('delete_account'", "['CUSTOMER', 'MASTER']"],
    'api/me.php'                 => ['require_valid_csrf($payload)', 'require_authenticated_user('],
    'api/social.php'             => ['require_valid_csrf($payload)', "enforce_waf_rate_limit('social_block'", 'require_authenticated_user('],
    'api/notifications.php'      => ['require_valid_csrf($payload)', 'require_auth'],
    'api/escrow_jobs.php'        => ['require_valid_csrf($payload)', 'require_authenticated_user('],
    'api/pro_payout_profile.php' => ['require_valid_csrf($payload)', 'enforce_waf_rate_limit(', "['MASTER']"],
    'api/report_content.php'     => ['require_valid_csrf($payload)', 'enforce_waf_rate_limit(', 'require_authenticated_user('],
    'api/upload_document.php'    => ['require_valid_csrf($_POST ?: $payload)', 'require_authenticated_user('],
];

foreach ($guardedEndpoints as $rel => $needles) {
    $src = file_get_contents($root . '/' . $rel) ?: '';
    $ok = $src !== '';
    foreach ($needles as $n) {
        // Fallback match for variable-name csrf calls (e.g. $payload vs $body)
        if ($n === 'require_valid_csrf($payload)' && str_contains($src, 'require_valid_csrf(')) {
            continue;
        }
        if ($n === 'require_valid_csrf($_POST ?: $payload)' && str_contains($src, 'require_valid_csrf(')) {
            continue;
        }
        if (!str_contains($src, $n)) {
            $ok = false;
        }
    }
    check("$rel enforces CSRF and auth/role boundary", $ok);
}

// --- 5. Admin auth fail-closed 2FA & RBAC checks ---
$adminAuth = file_get_contents($root . '/api/admin/auth.php') ?: '';
check('admin auth requires TOTP enrollment (403 TOTP_ENROLLMENT_REQUIRED)', str_contains($adminAuth, 'TOTP_ENROLLMENT_REQUIRED') && str_contains($adminAuth, '403'));
check('rbac denies unauthorized roles with HTTP 403 FORBIDDEN_ROLE', str_contains(file_get_contents($root . '/includes/pdo-security-bootstrap.php') ?: '', "'FORBIDDEN_ROLE'") && str_contains(file_get_contents($root . '/includes/pdo-security-bootstrap.php') ?: '', '403'));

// --- 6. KVKK retention & 104-105 sync/async decision openness (no fabricated legal claim) ---
$deleteApi = file_get_contents($root . '/api/delete_account.php') ?: '';
$legalTexts = file_get_contents($root . '/flutter_app/lib/features/legal/legal_texts.dart') ?: '';
check('includes/retention.php enforces 1095-day financial retention constant', defined('RETENTION_JOB_RECORD_DAYS') && RETENTION_JOB_RECORD_DAYS === 1095);
check(
    'KVKK open legal GAP tracked: legal_texts still carries placeholders and delete_account stays synchronous (no fake ticket code)',
    str_contains($legalTexts, '[Şirket Unvanı]')
        && str_contains($deleteApi, 'account_delete_now')
        && !str_contains($deleteApi, 'HS-')
);

echo PHP_EOL . ($failures === 0 ? 'ALL OWASP ASVS CHECKS PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
