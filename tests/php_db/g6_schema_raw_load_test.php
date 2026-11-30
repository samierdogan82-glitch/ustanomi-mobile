<?php
declare(strict_types=1);

/**
 * G6 — real MySQL 8.0 test: database/schema.sql must load AS-IS on a
 * real MySQL 8.0 server (no in-memory patching needed any more — the
 * one-off tests/php_db/load_schema.php CHECK-stripping workaround was
 * removed once this fix landed, see docs/ILERLEME.md G6). Before the
 * fix this failed with error 3823 on chk_payout_four_eyes /
 * chk_dual_four_eyes (a CHECK referencing a column that is also the
 * child side of an ON UPDATE CASCADE FK). Needs a local MySQL test
 * database; skips cleanly (exit 0) if one isn't configured, so this
 * never breaks CI.
 *
 * DESTRUCTIVE to the local test database: drops and recreates it from
 * schema.sql. Refuses to run against anything that doesn't look like a
 * local test DB (see the guard below).
 *
 * Run: php tests/php_db/g6_schema_raw_load_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/admin-security.php';

load_env_file();
$host = getenv('DB_HOST') ?: '';
$name = getenv('DB_NAME') ?: '';
if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
    echo "SKIPPED: no local DB_HOST configured (this is expected in CI).\n";
    exit(0);
}
if ($name === '' || str_contains(strtolower($name), 'prod')) {
    fwrite(STDERR, "Refusing: DB_NAME='$name' looks like it could be production.\n");
    exit(1);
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

$host2 = getenv('DB_HOST') ?: '127.0.0.1';
$port  = getenv('DB_PORT') ?: '3306';
$user  = getenv('DB_USER') ?: 'root';
$pass  = getenv('DB_PASS') ?: '';

$pdo = new PDO(
    sprintf('mysql:host=%s;port=%s;charset=utf8mb4', $host2, $port),
    $user,
    $pass,
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);
$pdo->exec('SET NAMES utf8mb4');

// Start from a clean slate so this is a true "does schema.sql load as-is"
// test, not "does it load on top of whatever was there before".
$pdo->exec("DROP DATABASE IF EXISTS `$name`");
$pdo->exec("CREATE DATABASE `$name` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci");
$pdo->exec("USE `$name`");

$schemaPath = __DIR__ . '/../../database/schema.sql';
$sql = file_get_contents($schemaPath);
if ($sql === false) {
    fwrite(STDERR, "Could not read $schemaPath\n");
    exit(1);
}

// Same CRLF-agnostic splitting as load_schema.php — but NO CHECK removal.
$statements = array_filter(array_map('trim', (array)preg_split('/;\r?\n/', $sql)));

$loadError = null;
try {
    foreach ($statements as $statement) {
        $withoutComments = trim((string)preg_replace('/^\s*--[^\n]*\n?/m', '', $statement));
        if ($withoutComments === '') {
            continue;
        }
        $pdo->exec($withoutComments);
    }
} catch (PDOException $e) {
    $loadError = $e;
}

check(
    'G6: database/schema.sql loads AS-IS on real MySQL 8.0 (no in-memory patching)',
    $loadError === null
);
if ($loadError !== null) {
    echo '  hata: ' . $loadError->getMessage() . PHP_EOL;
}

if ($loadError === null) {
    // The CHECK constraints must still be ENFORCED, not just present —
    // prove the four-eyes rule actually rejects a self-approval row.
    $pdo->exec("USE `$name`");
    $pdo->prepare("INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active) VALUES ('g6-admin@test.local', 'x', 'G6 Test Admin', 'SUPER_ADMIN', '', 0, 1)")
        ->execute();
    $adminId = (int)$pdo->lastInsertId();

    $violated = false;
    try {
        $pdo->prepare(
            "INSERT INTO payout_batches (batch_code, idempotency_key, status, items_count, gross_kurus, pro_net_kurus, platform_fee_kurus, items_json, created_by_admin_id, approved_by_admin_id, approved_at)
             VALUES ('G6-SELF-APPROVE', 'g6-self-approve-idem-key', 'APPROVED', 1, 100000, 88000, 12000, '[]', :a, :a, NOW())"
        )->execute([':a' => $adminId]);
    } catch (PDOException $e) {
        $violated = str_contains($e->getMessage(), 'chk_payout_four_eyes') || str_contains($e->getMessage(), 'CONSTRAINT');
        echo '  (beklenen red, four-eyes CHECK): ' . $e->getMessage() . PHP_EOL;
    }
    check('G6: chk_payout_four_eyes rejects created_by_admin_id = approved_by_admin_id (self-approval)', $violated);
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
