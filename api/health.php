<?php

declare(strict_types=1);

/**
 * GET /api/health.php — deploy check, no sign-in:
 *   {status: ok|migrations_pending|db_down, commit, schema, pendingMigrations}
 * 200 when ok, 503 otherwise (uptime monitors and scripts/server-deploy.sh
 * can rely on the code). Names no table, credential or path; the commit is
 * the short hash of a public repository.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/health.php';

$root = dirname(__DIR__);
$files = health_migration_files($root . '/database/migrations');
$dbOk = false;
$applied = [];
try {
    $applied = db()->query('SELECT filename FROM schema_migrations')->fetchAll(PDO::FETCH_COLUMN);
    $dbOk = true;
} catch (Throwable $e) {
    error_log('health: ' . get_debug_type($e));
}
$state = health_schema_state($files, array_map('strval', $applied));
$status = health_status($dbOk, $dbOk ? $state['pending'] : []);

header('Cache-Control: no-store');
json_response([
    'status'            => $status,
    'commit'            => health_git_commit($root),
    'schema'            => $dbOk ? $state['latest'] : null,
    'pendingMigrations' => $dbOk ? count($state['pending']) : null,
    'media'             => health_media_capabilities(),
], $status === 'ok' ? 200 : 503);
