<?php

declare(strict_types=1);

/**
 * POST /api/session_refresh.php {refreshToken} -> new PHP session + rotated
 * refresh token. Called by the app when a request answers 401 (the PHP
 * session expired) or on start-up. No CSRF token: there is no session yet,
 * and the refresh token in the body is itself the secret (never a cookie).
 *
 * 200 {status: ok, refreshToken, userId, role}
 * 401 {errorCode: SESSION_EXPIRED}   unknown / expired / revoked / reused token: sign in again
 * 409 {errorCode: REFRESH_RACE}      the app's parallel refresh already rotated it: use that one
 * 403 ACCOUNT_SUSPENDED              (respond_account_suspended)
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/auth-sessions.php';

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'errorCode' => 'METHOD_NOT_ALLOWED'], 405);
}
enforce_waf_rate_limit('session_refresh', 30, 600);
$payload = read_json_body(2048);
$token = (string)($payload['refreshToken'] ?? '');

$pdo = db();
$r = auth_session_refresh($pdo, $token, auth_device_label($_SERVER));

switch ($r['outcome']) {
    case 'ROTATE':
        session_regenerate_id(true);
        $_SESSION['user_id']   = $r['userId'];
        $_SESSION['user_role'] = $r['role'];
        log_security_audit('SESSION_REFRESHED', 'USER', (string)$r['userId']);
        json_response(['status' => 'ok', 'refreshToken' => $r['token'], 'userId' => $r['userId'], 'role' => $r['role']]);
    case 'RACE':
        json_response(['status' => 'error', 'errorCode' => 'REFRESH_RACE', 'message' => 'Oturum az önce yenilendi.'], 409);
    case 'SUSPENDED':
        $s = $pdo->prepare('SELECT suspended_reason FROM users WHERE id = :id');
        $s->execute([':id' => (int)($r['userId'] ?? 0)]);
        respond_account_suspended((string)($s->fetchColumn() ?: ''), (int)($r['userId'] ?? 0));
    case 'REUSED':
        log_security_audit('REFRESH_TOKEN_REUSED', 'USER', (string)($r['userId'] ?? ''));
        // fall through: the user signs in again on every device
    default:
        json_response(['status' => 'error', 'errorCode' => 'SESSION_EXPIRED', 'message' => 'Oturumun sona erdi, lütfen yeniden giriş yap.'], 401);
}
