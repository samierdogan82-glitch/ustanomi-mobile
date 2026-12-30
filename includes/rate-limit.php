<?php
declare(strict_types=1);

/**
 * Server-side rate limiting backed by the `rate_limits` table (fixed windows).
 *
 * The old limiter kept its counters in $_SESSION, so clearing the cookie reset
 * it. Counters are now keyed by (bucket, subject) where subject is the user id
 * when signed in and otherwise the client IP, so neither a new session nor a
 * new account per request helps. Pure helpers are unit-tested.
 */

/** "u:<id>" for signed-in users, "ip:<addr>" otherwise (IPv6 /64 so one host cannot rotate). */
function rate_limit_subject(?int $userId, string $ip): string
{
    if ($userId !== null && $userId > 0) {
        return 'u:' . $userId;
    }
    $ip = trim($ip);
    if (str_contains($ip, ':')) {
        $packed = @inet_pton($ip);
        if ($packed !== false && strlen($packed) === 16) {
            return 'ip:' . bin2hex(substr($packed, 0, 8)) . '/64';
        }
    }
    return 'ip:' . ($ip === '' ? 'unknown' : $ip);
}

/** Start of the fixed window containing $now. */
function rate_limit_window_start(int $now, int $windowSeconds): int
{
    $windowSeconds = max(1, $windowSeconds);
    return $now - ($now % $windowSeconds);
}

/** Client IP: first hop of X-Forwarded-For only when behind our own proxy, else REMOTE_ADDR. */
function rate_limit_client_ip(array $server): string
{
    $trustProxy = (getenv('TRUST_PROXY') ?: '') === '1';
    if ($trustProxy && !empty($server['HTTP_X_FORWARDED_FOR'])) {
        $first = trim(explode(',', (string)$server['HTTP_X_FORWARDED_FOR'])[0]);
        if (filter_var($first, FILTER_VALIDATE_IP)) {
            return $first;
        }
    }
    return (string)($server['REMOTE_ADDR'] ?? '');
}

/**
 * Increments the counter and returns the new count for this window.
 * Throws PDOException when the table is missing (caller falls back).
 */
function rate_limit_hit(PDO $pdo, string $bucket, string $subject, int $windowStart): int
{
    $pdo->prepare(
        'INSERT INTO rate_limits (bucket, subject, window_start, hits)
         VALUES (:b, :s, FROM_UNIXTIME(:w), 1)
         ON DUPLICATE KEY UPDATE hits = hits + 1'
    )->execute([':b' => $bucket, ':s' => $subject, ':w' => $windowStart]);
    $q = $pdo->prepare('SELECT hits FROM rate_limits WHERE bucket = :b AND subject = :s AND window_start = FROM_UNIXTIME(:w)');
    $q->execute([':b' => $bucket, ':s' => $subject, ':w' => $windowStart]);
    return (int)$q->fetchColumn();
}

/** Occasionally drops windows older than a day so the table stays small. */
function rate_limit_gc(PDO $pdo): void
{
    if (random_int(1, 200) === 1) {
        $pdo->exec('DELETE FROM rate_limits WHERE window_start < (UTC_TIMESTAMP() - INTERVAL 1 DAY)');
    }
}
