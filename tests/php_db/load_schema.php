<?php
declare(strict_types=1);

/**
 * ⚠ TEST-ONLY LOADER — DOES NOT REPRESENT THE PRODUCTION SCHEMA. ⚠
 *
 * database/schema.sql fails to load as-is on a real MySQL 8.0 server:
 * MySQL error 3823 ("Column ... cannot be used in a check constraint ...
 * needed in a foreign key constraint ... referential action") on two CHECK
 * constraints (chk_payout_four_eyes, chk_dual_four_eyes) whose column is
 * also part of an ON UPDATE CASCADE foreign key. This is a pre-existing
 * issue, unrelated to Paket 3/G2 (docs/ILERLEME.md G6) — its relationship
 * to the real production schema has NOT been verified from this session.
 *
 * This script reads database/schema.sql, strips those two CHECK
 * constraints IN MEMORY (schema.sql itself is never touched), and loads
 * the result into whatever database the environment points at. It is a
 * convenience for local DB-backed test runs (tests/php_db/) only.
 *
 * Run: php tests/php_db/load_schema.php
 * Reads DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS the same way includes/
 * pdo-security-bootstrap.php's db() does (ustanomi.env or USTANOMI_ENV_FILE).
 * Refuses to run against anything that doesn't look like a local test DB
 * (see the host/name guard below) — this is not a production migration
 * tool.
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';

load_env_file();

$host = getenv('DB_HOST') ?: '127.0.0.1';
$name = getenv('DB_NAME') ?: '';

if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
    fwrite(STDERR, "Refusing: DB_HOST='$host' is not localhost. This tool only ever targets a local test database.\n");
    exit(1);
}
if ($name === '' || str_contains(strtolower($name), 'prod')) {
    fwrite(STDERR, "Refusing: DB_NAME='$name' looks like it could be production. Set a clearly-local test DB_NAME.\n");
    exit(1);
}

$schemaPath = __DIR__ . '/../../database/schema.sql';
$sql = file_get_contents($schemaPath);
if ($sql === false) {
    fwrite(STDERR, "Could not read $schemaPath\n");
    exit(1);
}

// The two known-bad lines (MySQL error 3823, see header). Removed only in
// this in-memory copy; database/schema.sql on disk is never modified.
$patched = preg_replace(
    [
        '/^\s*CONSTRAINT chk_payout_four_eyes CHECK[^\n]*\n/m',
        '/^\s*CONSTRAINT chk_dual_four_eyes CHECK[^\n]*,\r?\n/m',
    ],
    '',
    $sql
);
// Dropping the four-eyes CHECK leaves the preceding line's trailing comma
// dangling in payout_batches (the dual_four_eyes one already kept its own
// comma removed above). Fix the one dangling comma before the closing ')'.
$patched = (string)preg_replace(
    '/CONSTRAINT chk_payout_conservation CHECK \(pro_net_kurus \+ platform_fee_kurus = gross_kurus\),\s*\n\) ENGINE=InnoDB/',
    "CONSTRAINT chk_payout_conservation CHECK (pro_net_kurus + platform_fee_kurus = gross_kurus)\n) ENGINE=InnoDB",
    (string)$patched
);

$host2 = getenv('DB_HOST') ?: '127.0.0.1';
$port  = getenv('DB_PORT') ?: '3306';
$user  = getenv('DB_USER') ?: 'root';
$pass  = getenv('DB_PASS') ?: '';

// No dbname in the DSN: schema.sql does its own CREATE DATABASE + USE.
$pdo = new PDO(
    sprintf('mysql:host=%s;port=%s;charset=utf8mb4', $host2, $port),
    $user,
    $pass,
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);
// mysqlnd's "Unknown OS character set" guess (seen with Turkish locales,
// cp857) can desync statement parsing further down a multi-statement
// script; force the charset explicitly instead of letting it guess.
$pdo->exec('SET NAMES utf8mb4');

// Git on this machine checks out schema.sql with CRLF line endings, so a
// literal ";\n" split (tried first) silently found zero statement
// boundaries; split on the line ending agnostically instead.
$statements = array_filter(array_map('trim', (array)preg_split('/;\r?\n/', $patched)));
foreach ($statements as $statement) {
    // A statement block can have leading "-- comment" lines before the
    // real SQL (e.g. the file's header comment before CREATE DATABASE);
    // strip those rather than skipping the whole block.
    $withoutComments = trim((string)preg_replace('/^\s*--[^\n]*\n?/m', '', $statement));
    if ($withoutComments === '') {
        continue;
    }
    $pdo->exec($withoutComments);
}

echo "Loaded (test-only, patched copy) into {$host2}:{$port} — CHECK constraints chk_payout_four_eyes and chk_dual_four_eyes were skipped (MySQL 3823, see docs/ILERLEME.md G6)." . PHP_EOL;
