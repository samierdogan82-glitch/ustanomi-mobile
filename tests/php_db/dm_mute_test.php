<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test for "Sessize al" (api/dm_chat_escrow.php action=mute).
 * Skips cleanly (exit 0) unless DB_HOST is local, so CI never breaks.
 *
 * Run: php tests/php_db/dm_mute_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/auth-sessions.php';
load_env_file();
$host = getenv('DB_HOST') ?: '';
if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
    echo "SKIPPED: no local DB_HOST configured (this is expected in CI).\n";
    exit(0);
}
$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}
$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();

function call(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_HTTPHEADER => array_merge(['Content-Type: application/json'], $headers), CURLOPT_TIMEOUT => 10]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}

/** Signs a user in over HTTP with a refresh token; returns [jar, csrf header]. */
function sign_in(PDO $pdo, string $base, int $userId, string $name): array
{
    $jar = sys_get_temp_dir() . "/dm-mute-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    $csrf = (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '');
    return [$jar, ['X-CSRF-Token: ' . $csrf]];
}

$pdo->exec("DELETE FROM users WHERE email LIKE 'mute-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('dm_send', 'session_refresh')");
$mk = static function (string $email, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550002222', 'x', :n, :r)")->execute([':e' => $email, ':n' => $email, ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$a = $mk('mute-test-a@test.local', 'CUSTOMER'); // sender
$b = $mk('mute-test-b@test.local', 'MASTER');   // receiver who mutes
$c = $mk('mute-test-c@test.local', 'CUSTOMER'); // outsider
[$jarA, $hA] = sign_in($pdo, $base, $a, 'a');
[$jarB, $hB] = sign_in($pdo, $base, $b, 'b');
[$jarC, $hC] = sign_in($pdo, $base, $c, 'c');
$dm = "$base/api/dm_chat_escrow.php";
$notifs = static fn(int $u): int => (int)$pdo->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $u AND notif_type = 'NEW_MESSAGE'")->fetchColumn();
$inbox = static function (string $jar) use ($dm): array {
    return call($jar, 'GET', "$dm?action=inbox")['body'];
};

// --- Before muting: a message notifies and counts ---
$s1 = call($jarA, 'POST', $dm, ['recipientUserId' => $b, 'messageBody' => 'Merhaba usta'], $hA);
$thread = (string)($s1['body']['message']['threadCode'] ?? $s1['body']['threadCode'] ?? '');
check('first message sent', in_array($s1['code'], [200, 201], true) && $thread !== '');
// B replies so the thread is a normal conversation for B (not a request).
call($jarB, 'POST', $dm, ['recipientUserId' => $a, 'messageBody' => 'Merhaba'], $hB);
call($jarA, 'POST', $dm, ['recipientUserId' => $b, 'messageBody' => 'Fiyat alabilir miyim'], $hA);
$before = $notifs($b);
check('unmuted: receiver was notified', $before >= 1);
$in = $inbox($jarB);
$row = array_values(array_filter($in['threads'] ?? [], static fn(array $t): bool => $t['threadCode'] === $thread))[0] ?? [];
check('unmuted: thread not muted in inbox', ($row['muted'] ?? null) === false);
check('unmuted: badge counts the thread', (int)($in['totalUnread'] ?? 0) >= 1 && (int)($row['unread'] ?? 0) >= 1);

// --- Mute ---
$m = call($jarB, 'POST', $dm, ['action' => 'mute', 'threadCode' => $thread, 'muted' => true], $hB);
check('mute ok', $m['code'] === 200 && ($m['body']['muted'] ?? null) === true);
check('mute is idempotent', call($jarB, 'POST', $dm, ['action' => 'mute', 'threadCode' => $thread, 'muted' => true], $hB)['code'] === 200);
// An unread NEW_MESSAGE for a thread is not repeated, so read them first:
// otherwise "no new notification" would hold with or without the mute.
$pdo->exec("UPDATE user_notifications SET is_read = 1 WHERE user_id = $b");
call($jarA, 'POST', $dm, ['recipientUserId' => $b, 'messageBody' => 'Orada misiniz'], $hA);
check('muted: no new notification', $notifs($b) === $before);
$in = $inbox($jarB);
$row = array_values(array_filter($in['threads'] ?? [], static fn(array $t): bool => $t['threadCode'] === $thread))[0] ?? [];
check('muted: message still delivered (thread unread grows)', (int)($row['unread'] ?? 0) >= 2 && ($row['muted'] ?? null) === true);
check('muted: thread does not count in the badge', (int)($in['totalUnread'] ?? -1) === 0);
check('muted: thread page says muted', (call($jarB, 'GET', "$dm?threadCode=$thread")['body']['muted'] ?? null) === true);
check('mute is per user: sender side not muted', (call($jarA, 'GET', "$dm?threadCode=$thread")['body']['muted'] ?? null) === false);

// --- Only participants may mute ---
check('outsider cannot mute (404)', call($jarC, 'POST', $dm, ['action' => 'mute', 'threadCode' => $thread, 'muted' => true], $hC)['code'] === 404);
check('bad thread code (404)', call($jarB, 'POST', $dm, ['action' => 'mute', 'threadCode' => "x' OR 1=1", 'muted' => true], $hB)['code'] === 404);

// --- Unmute ---
$u = call($jarB, 'POST', $dm, ['action' => 'mute', 'threadCode' => $thread, 'muted' => false], $hB);
check('unmute ok', ($u['body']['muted'] ?? null) === false);
call($jarA, 'POST', $dm, ['recipientUserId' => $b, 'messageBody' => 'Tekrar merhaba'], $hA);
check('unmuted again: notification is back', $notifs($b) === $before + 1);
check('unmuted again: badge counts', (int)($inbox($jarB)['totalUnread'] ?? 0) >= 1);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
