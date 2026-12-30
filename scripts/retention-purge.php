<?php
declare(strict_types=1);

/**
 * CLI-only KVKK retention purge job (N03-SAKLAMA S-4 / SD-1).
 *
 * Dry-run by default (prints only aggregate counts, zero PII or paths):
 *   php scripts/retention-purge.php --dry-run
 *   php scripts/retention-purge.php --apply --batch=5000
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/retention.php';

$apply = in_array('--apply', $argv, true);
$batch = 5000;
foreach ($argv as $arg) {
    if (str_starts_with($arg, '--batch=')) {
        $batch = max(1, min(5000, (int)substr($arg, 8)));
    }
}

$pdo = db();
$res = retention_purge($pdo, retention_uploads_root(), $apply, null, $batch);
if ($apply && $res['total'] > 0) {
    log_security_audit('RETENTION_PURGE', 'SYSTEM', 'retention', [
        'counts' => $res['counts'],
        'total'  => $res['total'],
    ]);
}

echo json_encode($res, JSON_UNESCAPED_UNICODE) . "\n";
