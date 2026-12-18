<?php
declare(strict_types=1);

/**
 * CLI-only in-place v1 -> v2 identity hash upgrade helper (S-1 / O8 / SD-2).
 *
 * Computes HMAC-SHA256 over the stored v1 SHA-256 hex digest directly inside
 * the database — no plaintext TCKN/VKN file is ever required or printed.
 *
 * Dry-run by default:
 *   php scripts/upgrade-identity-hash.php --dry-run
 *   php scripts/upgrade-identity-hash.php --apply
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/identity-hash.php';

load_env_file();
$key = identity_hash_key();
$apply = in_array('--apply', $argv, true);

$res = identity_upgrade_v1_rows(db(), $key, $apply);
echo json_encode($res, JSON_UNESCAPED_UNICODE) . "\n";
exit($res['ok'] ? 0 : 1);
