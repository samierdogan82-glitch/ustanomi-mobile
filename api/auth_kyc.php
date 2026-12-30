<?php
declare(strict_types=1);
/**
 * Closed legacy authentication tombstone (N03-PAROLA / P-3).
 *
 * Kept only to return an explicit 403 PILOT_OTP_ONLY to stale clients/bots
 * instead of an ambiguous 404. Performs zero account lookups, password checks,
 * or login session writes (still enforces session CSRF and rate_limits).
 * Historical reset tokens are pruned by includes/retention.php.
 */
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('auth_kyc', 10, 300);

$action = trim((string)($payload['action'] ?? 'login'));

// Pilot authentication uses verified SMS OTP (or Sign in with Apple) only.
// Do not look up an account, verify a password, mint a reset token or issue a session here.
if (in_array($action, ['login', 'register_kyc', 'forgot_password_request', 'forgot_password_reset'], true)) {
    json_response([
        'status' => 'error', 'errorCode' => 'PILOT_OTP_ONLY',
        'message' => 'Bu işlem pilotta kapalı. Telefonunuza gelen doğrulama koduyla giriş yapın.',
    ], 403);
}

json_response(['status' => 'error', 'message' => 'Geçersiz kimlik doğrulama işlemi.'], 400);
