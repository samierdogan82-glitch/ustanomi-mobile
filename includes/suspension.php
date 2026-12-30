<?php
declare(strict_types=1);

/**
 * Account suspension (admin "suspend" in api/admin/users.php).
 *
 * A suspended user keeps the row (is_active stays 1) but cannot sign in, keeps
 * no session, and disappears from every public listing. Pure helpers live here
 * so tests/php/suspension_test.php can cover the decision without a database.
 */

const USTANOMI_SUSPENDED_CODE    = 'ACCOUNT_SUSPENDED';
const USTANOMI_SUSPENDED_MESSAGE = 'Hesabınız askıya alındı.';

/** True when the users row carries the suspension flag. */
function user_is_suspended(array $row): bool
{
    return (int)($row['is_suspended'] ?? 0) === 1;
}

/**
 * Error envelope for a suspended account (HTTP 403). `errorCode` is what the
 * mobile client switches on; `error` keeps the older `{success:false, error}`
 * readers working.
 *
 * @return array{status: string, success: bool, errorCode: string, error: string, message: string}
 */
function suspended_payload(?string $reason): array
{
    $message = trim((string)$reason);
    if ($message === '') {
        $message = USTANOMI_SUSPENDED_MESSAGE;
    }
    return [
        'status'    => 'error',
        'success'   => false,
        'errorCode' => USTANOMI_SUSPENDED_CODE,
        'error'     => USTANOMI_SUSPENDED_CODE,
        'message'   => mb_substr($message, 0, 500),
    ];
}

/**
 * WHERE fragment that drops content whose author is suspended, for queries
 * that do not already join `users`. Mirrors blocked_filter_sql().
 */
function suspended_author_filter_sql(string $authorExpr): string
{
    if (preg_match('/^[a-z_]+(\.[a-z_]+)?$/', $authorExpr) !== 1) {
        throw new InvalidArgumentException('bad author column');
    }
    return "NOT EXISTS (SELECT 1 FROM users su WHERE su.id = $authorExpr AND su.is_suspended = 1)";
}

/** Drops the PHP session completely (data + id) so the cookie is worthless. */
function destroy_current_session(): void
{
    if (session_status() !== PHP_SESSION_ACTIVE) {
        return;
    }
    $_SESSION = [];
    if (ini_get('session.use_cookies')) {
        $p = session_get_cookie_params();
        setcookie(session_name(), '', time() - 42000, $p['path'], $p['domain'], (bool)$p['secure'], (bool)$p['httponly']);
    }
    session_destroy();
}

/** Ends the request with the 403 suspension envelope and no session. */
function respond_account_suspended(?string $reason, ?int $userId = null, array $extra = []): never
{
    if (function_exists('log_security_audit') && $userId !== null) {
        log_security_audit('ACCOUNT_SUSPENDED_DENIED', 'USER', (string)$userId);
    }
    destroy_current_session();
    json_response(array_merge(suspended_payload($reason), $extra), 403);
}
