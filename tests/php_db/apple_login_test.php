<?php
declare(strict_types=1);

/**
 * Sign in with Apple, server side.
 *  A) apple_login_resolve_user() on a throwaway database (<DB_NAME>_apple_test,
 *     loaded from schema.sql, dropped afterwards): first sign-in creates a
 *     phone-less customer + identity row, the next one finds the same user,
 *     an e-mail already used by another account is never auto-linked.
 *  B) api/apple_login.php over HTTP on the local server (T1_BASE_URL, default
 *     http://127.0.0.1:8099): with APPLE_CLIENT_ID unset it is fail-closed (503)
 *     and creates nothing.
 * Skips cleanly (exit 0) without a local MySQL.
 *
 * Run: php tests/php_db/apple_login_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/auth/apple_login.php';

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

$pdo = new PDO(
    sprintf('mysql:host=%s;port=%s;charset=utf8mb4', $host, getenv('DB_PORT') ?: '3306'),
    getenv('DB_USER') ?: 'root',
    getenv('DB_PASS') ?: '',
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC, PDO::ATTR_EMULATE_PREPARES => false]
);
$db = (getenv('DB_NAME') ?: 'ustanomi') . '_apple_test';
$pdo->exec("DROP DATABASE IF EXISTS `$db`");
$pdo->exec("CREATE DATABASE `$db` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci");
$pdo->exec("USE `$db`");

try {
    $sql = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
    foreach (array_filter(array_map('trim', (array)preg_split('/;\r?\n/', $sql))) as $statement) {
        $statement = trim((string)preg_replace('/^\s*--[^\n]*\n?/m', '', $statement));
        if ($statement !== '') {
            $pdo->exec($statement);
        }
    }

    $claims = ['sub' => '000111.apple-sub.2222', 'email' => 'abc@privaterelay.appleid.com', 'email_verified' => true, 'is_private_email' => true];

    // A) first sign-in = sign-up
    $first = apple_login_resolve_user($pdo, $claims, 'Ayşe Yılmaz');
    check('first sign-in creates a user', $first['created'] === true && $first['id'] > 0);
    $row = $pdo->query('SELECT email, phone, full_name, role, is_active FROM users WHERE id = ' . $first['id'])->fetch();
    check('new user is an active CUSTOMER', $row['role'] === 'CUSTOMER' && (int)$row['is_active'] === 1);
    check('new user has no phone', $row['phone'] === '');
    check('Apple relay e-mail is used as the account e-mail', $row['email'] === 'abc@privaterelay.appleid.com');
    check('name from the app is kept', $row['full_name'] === 'Ayşe Yılmaz');
    $identity = $pdo->query("SELECT user_id, email, last_login_at FROM user_identities WHERE provider = 'APPLE' AND provider_subject = '000111.apple-sub.2222'")->fetch();
    check('identity row links the Apple subject to the user', $identity !== false && (int)$identity['user_id'] === $first['id']);
    check('last_login_at stamped', $identity !== false && $identity['last_login_at'] !== null);

    // same Apple account again (Apple omits the e-mail and name after the first time)
    $again = apple_login_resolve_user($pdo, ['sub' => '000111.apple-sub.2222', 'email' => null, 'email_verified' => false, 'is_private_email' => false], '');
    check('second sign-in finds the same user', $again['created'] === false && $again['id'] === $first['id']);
    check('no duplicate user created', (int)$pdo->query('SELECT COUNT(*) FROM users')->fetchColumn() === 1);

    // e-mail already owned by a phone account: separate user, never auto-linked
    $pdo->exec("INSERT INTO users (email, phone, password_hash, full_name) VALUES ('taken@example.com', '+905551112233', 'x', 'Telefon Hesabı')");
    $phoneUserId = (int)$pdo->lastInsertId();
    $other = apple_login_resolve_user($pdo, ['sub' => '000999.other', 'email' => 'taken@example.com', 'email_verified' => true, 'is_private_email' => false], '');
    check('e-mail collision creates a separate user', $other['created'] === true && $other['id'] !== $phoneUserId);
    $otherEmail = (string)$pdo->query('SELECT email FROM users WHERE id = ' . $other['id'])->fetchColumn();
    check('colliding account gets a placeholder e-mail', str_ends_with($otherEmail, '@' . APPLE_PLACEHOLDER_EMAIL_DOMAIN));
    check('no name -> neutral display name', (string)$pdo->query('SELECT full_name FROM users WHERE id = ' . $other['id'])->fetchColumn() === APPLE_DEFAULT_DISPLAY_NAME);

    // suspended / deactivated accounts come back flagged, not silently recreated
    $pdo->exec('UPDATE users SET is_suspended = 1, suspended_reason = "test" WHERE id = ' . $first['id']);
    $suspended = apple_login_resolve_user($pdo, $claims, '');
    check('suspended account is returned as suspended', $suspended['id'] === $first['id'] && user_is_suspended($suspended));
    $pdo->exec('UPDATE users SET is_suspended = 0, is_active = 0 WHERE id = ' . $first['id']);
    $inactiveRefused = false;
    try {
        apple_login_resolve_user($pdo, $claims, '');
    } catch (RuntimeException $e) {
        $inactiveRefused = $e->getMessage() === 'ACCOUNT_INACTIVE';
    }
    check('deactivated account is refused', $inactiveRefused);
} finally {
    $pdo->exec("DROP DATABASE IF EXISTS `$db`");
}

// B) endpoint is fail-closed without APPLE_CLIENT_ID (the local server's env has none)
$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$ch = curl_init($base . '/api/apple_login.php');
curl_setopt_array($ch, [
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_POST           => true,
    CURLOPT_POSTFIELDS     => json_encode(['action' => 'login', 'identityToken' => 'x.y.z']),
    CURLOPT_HTTPHEADER     => ['Content-Type: application/json'],
    CURLOPT_TIMEOUT        => 10,
]);
$body = curl_exec($ch);
$status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
curl_close($ch);
if ($body === false || $status === 0) {
    echo "SKIP endpoint check: local server not reachable at $base\n";
} else {
    $json = json_decode((string)$body, true);
    check('endpoint without APPLE_CLIENT_ID -> 503', $status === 503);
    check('endpoint reports APPLE_LOGIN_NOT_CONFIGURED', ($json['errorCode'] ?? '') === 'APPLE_LOGIN_NOT_CONFIGURED');
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
