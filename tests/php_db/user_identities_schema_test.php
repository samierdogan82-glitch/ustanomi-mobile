<?php
declare(strict_types=1);

/**
 * user_identities (Sign in with Apple / Google): schema.sql must create it with
 * one row per (provider, provider_subject) and cascade it away with the user.
 * Loads schema.sql into a throwaway database (<DB_NAME>_identities_test) and
 * drops it afterwards; the configured DB_NAME is never touched. Skips cleanly
 * (exit 0) without a local MySQL, so CI stays green.
 *
 * Run: php tests/php_db/user_identities_schema_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';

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
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);
$db = (getenv('DB_NAME') ?: 'ustanomi') . '_identities_test';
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

    $exists = (int)$pdo->query("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name = 'user_identities'")->fetchColumn();
    check('schema.sql creates user_identities', $exists === 1);

    if ($exists === 1) {
        $pdo->exec("INSERT INTO users (email, phone, password_hash, full_name) VALUES ('apple-a@test.local', '', 'x', 'A')");
        $userId = (int)$pdo->lastInsertId();
        $ins = $pdo->prepare('INSERT INTO user_identities (user_id, provider, provider_subject, email) VALUES (:u, :p, :s, :e)');
        $ins->execute([':u' => $userId, ':p' => 'APPLE', ':s' => '001234.abc', ':e' => 'x@privaterelay.appleid.com']);

        $duplicateRejected = false;
        try {
            $ins->execute([':u' => $userId, ':p' => 'APPLE', ':s' => '001234.abc', ':e' => null]);
        } catch (PDOException $e) {
            $duplicateRejected = str_contains($e->getMessage(), '1062');
        }
        check('same (provider, subject) cannot belong to two rows', $duplicateRejected);

        $ins->execute([':u' => $userId, ':p' => 'GOOGLE', ':s' => '001234.abc', ':e' => null]);
        check('same subject under another provider is a separate identity', true);

        $pdo->exec("DELETE FROM users WHERE id = $userId");
        $left = (int)$pdo->query("SELECT COUNT(*) FROM user_identities WHERE user_id = $userId")->fetchColumn();
        check('deleting the user removes its identities', $left === 0);
    }
} finally {
    $pdo->exec("DROP DATABASE IF EXISTS `$db`");
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
