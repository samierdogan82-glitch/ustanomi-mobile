<?php
declare(strict_types=1);

/**
 * CLI-only v1 -> v2 identity hash upgrade helper (S-1 / O8).
 *
 * Dry-run by default (prints only row counts, never raw TCKN/VKN or user PII):
 *   php scripts/upgrade-identity-hash.php
 *   php scripts/upgrade-identity-hash.php --apply --input=/secure/id-map.json
 *
 * The JSON map format (only needed when v1 rows exist) is:
 *   {"12": "62601815964", "18": {"tckn": "...", "taxId": "..."}}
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
$inputPath = '';
foreach ($argv as $arg) {
    if (str_starts_with($arg, '--input=')) {
        $inputPath = trim(substr($arg, 8));
    }
}

$rawMap = [];
if ($inputPath !== '') {
    if (!is_file($inputPath) || !is_readable($inputPath)) {
        fwrite(STDERR, "error: unreadable --input file\n");
        exit(2);
    }
    $decoded = json_decode((string)file_get_contents($inputPath), true);
    if (!is_array($decoded)) {
        fwrite(STDERR, "error: --input file must contain a JSON object\n");
        exit(2);
    }
    $rawMap = $decoded;
}

$res = identity_upgrade_v1_rows(db(), $rawMap, $key, $apply);
echo json_encode($res, JSON_UNESCAPED_UNICODE) . "\n";
