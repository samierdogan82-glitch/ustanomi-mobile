<?php

declare(strict_types=1);

/**
 * 30-day refresh tokens for the app (auth_sessions). The PHP session cookie
 * dies after ~24 min idle; the app keeps a refresh token in secure storage
 * and trades it at api/session_refresh.php for a new PHP session plus a new
 * token (rotation). Only sha256(token) is stored.
 *
 * Reuse of a rotated token means it was copied: every session of that user
 * is revoked. A grace period covers the app's own concurrent refresh calls.
 * Decision logic is pure (auth_refresh_decision), tested without a DB in
 * tests/php/auth_sessions_test.php.
 */

const AUTH_SESSION_TTL_DAYS = 30;
const AUTH_SESSION_REUSE_GRACE_SECONDS = 30;

function auth_token_new(): string
{
    return bin2hex(random_bytes(32));
}

function auth_token_hash(string $token): string
{
    return hash('sha256', $token);
}

/** Well-formed token: exactly 64 lower-case hex chars. */
function auth_token_valid_format(string $token): bool
{
    return (bool)preg_match('/^[0-9a-f]{64}$/', $token);
}

/** Short, harmless device label from the User-Agent (shown in a future "devices" list). */
function auth_device_label(array $server): string
{
    $ua = (string)($server['HTTP_USER_AGENT'] ?? '');
    return mb_substr((string)preg_replace('/[^\p{L}\p{N} ._\-\/();:,]/u', '', $ua), 0, 80);
}

/**
 * What a refresh request should do.
 * $row: auth_sessions row (expires_at, revoked_at, revoked_reason as 'Y-m-d H:i:s') or null.
 * $user: users row (is_active, is_suspended) or null.
 *
 * @return 'ROTATE'|'INVALID'|'EXPIRED'|'REUSED'|'RACE'|'INACTIVE'|'SUSPENDED'
 */
function auth_refresh_decision(?array $row, ?array $user, int $now): string
{
    if ($row === null) {
        return 'INVALID';
    }
    if ($row['revoked_at'] !== null) {
        if ((string)$row['revoked_reason'] !== 'ROTATED') {
            return 'INVALID';
        }
        // The app's own parallel refresh lost the race: not a theft.
        $since = $now - (int)strtotime((string)$row['revoked_at'] . ' UTC');
        return $since <= AUTH_SESSION_REUSE_GRACE_SECONDS ? 'RACE' : 'REUSED';
    }
    if ((int)strtotime((string)$row['expires_at'] . ' UTC') <= $now) {
        return 'EXPIRED';
    }
    if ($user === null || (int)$user['is_active'] !== 1) {
        return 'INACTIVE';
    }
    if ((int)($user['is_suspended'] ?? 0) === 1) {
        return 'SUSPENDED';
    }
    return 'ROTATE';
}

/** Creates a session row and returns the plain token (shown once, to the app). */
function auth_session_issue(PDO $pdo, int $userId, string $deviceLabel): string
{
    $token = auth_token_new();
    $pdo->prepare(
        'INSERT INTO auth_sessions (user_id, token_hash, device_label, expires_at)
         VALUES (:u, :h, :d, UTC_TIMESTAMP() + INTERVAL ' . AUTH_SESSION_TTL_DAYS . ' DAY)'
    )->execute([':u' => $userId, ':h' => auth_token_hash($token), ':d' => $deviceLabel]);
    // Housekeeping: rows dead for 60+ days.
    $pdo->prepare('DELETE FROM auth_sessions WHERE user_id = :u AND expires_at < UTC_TIMESTAMP() - INTERVAL 60 DAY')
        ->execute([':u' => $userId]);
    return $token;
}

/**
 * Trades a refresh token for a new one. Returns
 * ['outcome' => ROTATE, 'token' => new, 'userId', 'role'] or ['outcome' => <other>].
 */
function auth_session_refresh(PDO $pdo, string $token, string $deviceLabel): array
{
    if (!auth_token_valid_format($token)) {
        return ['outcome' => 'INVALID'];
    }
    $pdo->beginTransaction();
    try {
        $s = $pdo->prepare(
            "SELECT id, user_id, DATE_FORMAT(expires_at, '%Y-%m-%d %H:%i:%s') AS expires_at,
                    DATE_FORMAT(revoked_at, '%Y-%m-%d %H:%i:%s') AS revoked_at, revoked_reason
             FROM auth_sessions WHERE token_hash = :h LIMIT 1 FOR UPDATE"
        );
        $s->execute([':h' => auth_token_hash($token)]);
        $row = $s->fetch() ?: null;
        $user = null;
        if ($row !== null) {
            $u = $pdo->prepare('SELECT id, role, is_active, is_suspended FROM users WHERE id = :id LIMIT 1');
            $u->execute([':id' => (int)$row['user_id']]);
            $user = $u->fetch() ?: null;
        }
        $now = (int)$pdo->query('SELECT UNIX_TIMESTAMP(UTC_TIMESTAMP())')->fetchColumn();
        $outcome = auth_refresh_decision($row, $user, $now);

        if ($outcome === 'ROTATE') {
            $pdo->prepare("UPDATE auth_sessions SET revoked_at = UTC_TIMESTAMP(), revoked_reason = 'ROTATED', last_used_at = UTC_TIMESTAMP() WHERE id = :id")
                ->execute([':id' => (int)$row['id']]);
            $new = auth_session_issue($pdo, (int)$row['user_id'], $deviceLabel);
            $pdo->commit();
            return ['outcome' => 'ROTATE', 'token' => $new, 'userId' => (int)$user['id'], 'role' => (string)$user['role']];
        }
        if ($outcome === 'REUSED' || $outcome === 'SUSPENDED' || $outcome === 'INACTIVE') {
            auth_sessions_revoke_user($pdo, (int)$row['user_id'], $outcome);
        }
        $pdo->commit();
        return ['outcome' => $outcome] + ($row !== null ? ['userId' => (int)$row['user_id']] : []);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
}

/** Revokes every live session of a user (logout everywhere, deletion, suspension, theft). */
function auth_sessions_revoke_user(PDO $pdo, int $userId, string $reason): void
{
    $pdo->prepare('UPDATE auth_sessions SET revoked_at = UTC_TIMESTAMP(), revoked_reason = :r WHERE user_id = :u AND revoked_at IS NULL')
        ->execute([':r' => mb_substr($reason, 0, 16), ':u' => $userId]);
}

/** Revokes one token (logout on this device). Unknown or malformed tokens are ignored. */
function auth_session_revoke_token(PDO $pdo, string $token, string $reason = 'LOGOUT'): void
{
    if (!auth_token_valid_format($token)) {
        return;
    }
    $pdo->prepare('UPDATE auth_sessions SET revoked_at = UTC_TIMESTAMP(), revoked_reason = :r WHERE token_hash = :h AND revoked_at IS NULL')
        ->execute([':r' => $reason, ':h' => auth_token_hash($token)]);
}
