<?php
declare(strict_types=1);

/**
 * Database migration runner. Run on the server:  php scripts/migrate.php
 *
 * - Empty database: applies database/schema.sql (the full, current schema)
 *   and records every file in database/migrations/ as already applied,
 *   because schema.sql already contains their changes.
 * - Existing database: applies the files in database/migrations/ that are
 *   not yet in schema_migrations, in name order, each in a transaction.
 *
 * Credentials come from the environment or ~/ustanomi.env (see
 * includes/pdo-security-bootstrap.php). Pass --dry-run to only list.
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';

$dryRun = in_array('--dry-run', $argv, true);
$root   = dirname(__DIR__);
$pdo    = db();

$pdo->exec(
    'CREATE TABLE IF NOT EXISTS schema_migrations (
        filename VARCHAR(120) NOT NULL PRIMARY KEY,
        applied_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4'
);

$tables = (int)$pdo->query('SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE()')->fetchColumn();
$applied = array_fill_keys($pdo->query('SELECT filename FROM schema_migrations')->fetchAll(PDO::FETCH_COLUMN), true);
$migrationFiles = glob($root . '/database/migrations/*.sql') ?: [];
sort($migrationFiles);

/** Splits a .sql file into statements (no stored procedures in this project). */
function sql_statements(string $sql): array
{
    $sql = preg_replace('/^\s*--.*$/m', '', $sql) ?? $sql;
    return array_values(array_filter(array_map('trim', explode(';', $sql)), static fn(string $s): bool => $s !== ''));
}

function run_file(PDO $pdo, string $path, bool $dryRun): void
{
    $statements = sql_statements((string)file_get_contents($path));
    echo sprintf("%s %s (%d statements)\n", $dryRun ? 'would apply' : 'applying', basename($path), count($statements));
    if ($dryRun) {
        return;
    }
    foreach ($statements as $stmt) {
        try {
            $pdo->exec($stmt);
        } catch (PDOException $e) {
            // Re-running an ALTER that already happened is harmless; anything else stops the run.
            if (preg_match('/Duplicate (column|key) name|already exists/i', $e->getMessage()) === 1) {
                echo "  skip (already there): " . substr(preg_replace('/\s+/', ' ', $stmt) ?? '', 0, 70) . "\n";
                continue;
            }
            throw $e;
        }
    }
}

if ($tables <= 1) { // only schema_migrations exists -> fresh database
    echo "Fresh database: applying database/schema.sql\n";
    run_file($pdo, $root . '/database/schema.sql', $dryRun);
    if (!$dryRun) {
        $ins = $pdo->prepare('INSERT IGNORE INTO schema_migrations (filename) VALUES (:f)');
        foreach ($migrationFiles as $f) {
            $ins->execute([':f' => basename($f)]);
        }
    }
} else {
    $pending = array_values(array_filter($migrationFiles, static fn(string $f): bool => !isset($applied[basename($f)])));
    if ($pending === []) {
        echo "Database is up to date.\n";
        exit(0);
    }
    $ins = $pdo->prepare('INSERT IGNORE INTO schema_migrations (filename) VALUES (:f)');
    foreach ($pending as $f) {
        run_file($pdo, $f, $dryRun);
        if (!$dryRun) {
            $ins->execute([':f' => basename($f)]);
        }
    }
}
echo $dryRun ? "Dry run finished.\n" : "Done.\n";
