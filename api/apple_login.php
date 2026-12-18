<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/consent.php';
require_once __DIR__ . '/../includes/auth/apple_identity.php';
require_once __DIR__ . '/../includes/auth/apple_login.php';

/**
 * Sign in with Apple.
 *   action=nonce  -> a one-time nonce kept in the session; the app passes its
 *                    SHA-256 to Apple so the token is bound to this session.
 *   action=login  -> {identityToken, givenName?, familyName?, consent fields}
 * Fail-closed: without APPLE_CLIENT_ID (the bundle ID) nothing runs (503).
 */

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$clientId = trim((string)getenv('APPLE_CLIENT_ID'));
if ($clientId === '') {
    json_response([
        'status'    => 'error',
        'errorCode' => 'APPLE_LOGIN_NOT_CONFIGURED',
        'message'   => 'Apple ile giriş şu anda kullanılamıyor.',
    ], 503);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('apple_login', 10, 300);

$action = (string)($payload['action'] ?? '');

if ($action === 'nonce') {
    $nonce = bin2hex(random_bytes(16));
    $_SESSION['_apple_nonce'] = ['value' => $nonce, 'expires_at' => time() + 600];
    json_response(['status' => 'ok', 'nonce' => $nonce]);
}

if ($action !== 'login') {
    json_response(['status' => 'error', 'message' => 'Geçersiz işlem.'], 400);
}

// The nonce is single-use whatever happens next.
$pending = $_SESSION['_apple_nonce'] ?? null;
unset($_SESSION['_apple_nonce']);
$serverNonce = is_array($pending) && time() <= (int)($pending['expires_at'] ?? 0) ? (string)($pending['value'] ?? '') : '';

// First Apple sign-in is a sign-up: same 18+ / terms / KVKK gate as phone OTP.
$consent = validate_signup_consent($payload);
if ($consent['errors'] !== []) {
    log_security_audit($consent['underage'] ? 'UNDERAGE_SIGNUP_BLOCKED' : 'CONSENT_MISSING', 'APPLE_LOGIN', null);
    json_response(consent_error_payload($consent['errors'], ['verified' => false]), 400);
}

$token = (string)($payload['identityToken'] ?? '');
try {
    try {
        $claims = apple_verify_identity_token($token, $clientId, apple_jwks(), $serverNonce, time());
    } catch (RuntimeException $e) {
        if ($e->getMessage() !== 'APPLE_TOKEN_KEY_UNKNOWN') {
            throw $e;
        }
        // Apple rotated its keys since the cache was written.
        $claims = apple_verify_identity_token($token, $clientId, apple_jwks(true), $serverNonce, time());
    }
} catch (RuntimeException $e) {
    if ($e->getMessage() === 'APPLE_JWKS_UNAVAILABLE') {
        log_security_audit('APPLE_JWKS_UNAVAILABLE', 'APPLE_LOGIN', null);
        json_response(['status' => 'error', 'errorCode' => 'APPLE_UNAVAILABLE', 'message' => 'Apple şu anda yanıt vermiyor, lütfen tekrar deneyin.'], 503);
    }
    log_security_audit('APPLE_LOGIN_REJECTED', 'APPLE_LOGIN', null, ['exception_type' => get_debug_type($e)]);
    json_response(['status' => 'error', 'errorCode' => 'APPLE_TOKEN_INVALID', 'verified' => false, 'message' => 'Apple ile giriş doğrulanamadı. Lütfen tekrar deneyin.'], 401);
}

$pdo = db();
$name = trim((string)($payload['givenName'] ?? '') . ' ' . (string)($payload['familyName'] ?? ''));
try {
    $owner = apple_login_resolve_user($pdo, $claims, $name);
} catch (RuntimeException $e) {
    if ($e->getMessage() !== 'ACCOUNT_INACTIVE') {
        throw $e;
    }
    json_response(['status' => 'error', 'errorCode' => 'ACCOUNT_INACTIVE', 'verified' => false, 'message' => 'Bu hesap artık kullanılmıyor.'], 403);
}
if (user_is_suspended($owner)) {
    log_security_audit('APPLE_LOGIN_SUSPENDED', 'USER', (string)$owner['id']);
    respond_account_suspended($owner['suspended_reason'], null, ['verified' => false]);
}

session_regenerate_id(true);
$_SESSION['user_id']   = $owner['id'];
$_SESSION['user_role'] = $owner['role'];
log_security_audit($owner['created'] ? 'APPLE_USER_CREATED' : 'APPLE_LOGIN', 'USER', (string)$owner['id']);

$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
record_user_consent($pdo, (int)$user['id'], consent_client_ip($_SERVER), $consent['values']['birthDate']);
log_security_audit('CONSENT_RECORDED', 'USER', (string)$user['id'], ['version' => USTANOMI_TERMS_VERSION]);
require_once __DIR__ . '/../includes/auth-sessions.php';

json_response([
    'status'       => 'ok',
    'verified'     => true,
    'created'      => $owner['created'],
    'userId'       => (int)$user['id'],
    'role'         => (string)$user['role'],
    'fullName'     => e((string)$user['full_name']),
    'needsConsent' => false,
    'refreshToken' => auth_session_issue($pdo, (int)$user['id'], auth_device_label($_SERVER)),
]);
