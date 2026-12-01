<?php
declare(strict_types=1);

/**
 * Pro payout profile (IBAN, unvan, TCKN/VKN) — required before bidding.
 *   GET  /api/pro_payout_profile.php                       -> 200 {profile|null} (masked only)
 *   POST /api/pro_payout_profile.php {legalName, taxId, iban} -> 200 {profile}
 *        400 VALIDATION_ERROR {errors}, 503 PAYOUT_KEY_MISSING when the
 *        server has no USTANOMI_PAYOUT_KEY yet.
 * MASTER only (require_authenticated_user answers 403 FORBIDDEN_ROLE). The raw
 * IBAN is encrypted at rest (includes/payout.php) and never echoed back; the
 * audit log gets the last four digits only.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/payout.php';

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$user   = require_authenticated_user(['MASTER']);

/** @return array<string,mixed>|null */
function payout_load_row(PDO $pdo, int $userId): ?array
{
    $q = $pdo->prepare(
        'SELECT user_id, legal_name, tax_id_hash, iban_masked, iban_last4, provider, sub_merchant_key, status, updated_at
         FROM pro_payout_profiles WHERE user_id = :id LIMIT 1'
    );
    $q->execute([':id' => $userId]);
    $row = $q->fetch();
    return $row === false ? null : $row;
}

if ($method === 'GET') {
    $row = payout_load_row(db(), (int)$user['id']);
    json_response([
        'status'  => 'ok',
        'profile' => $row === null ? null : payout_profile_payload($row),
    ]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_waf_rate_limit('payout_profile', 10, 3600);

$v = validate_payout_payload($payload);
if ($v['errors'] !== []) {
    json_response([
        'status'    => 'error',
        'errorCode' => 'VALIDATION_ERROR',
        'message'   => reset($v['errors']),
        'errors'    => $v['errors'],
    ], 400);
}
$values = $v['values'];

load_env_file();
try {
    $key = payout_encryption_key();
} catch (RuntimeException $ex) {
    log_security_audit('PAYOUT_KEY_MISSING', 'USER', (string)$user['id'], ['reason' => $ex->getMessage()]);
    json_response([
        'status'    => 'error',
        'errorCode' => 'PAYOUT_KEY_MISSING',
        'message'   => 'Ödeme bilgileri şu an kaydedilemiyor; lütfen daha sonra tekrar deneyin.',
    ], 503);
}

$pdo      = db();
$existing = payout_load_row($pdo, (int)$user['id']);
$status   = payout_status_after_save($existing);

$stmt = $pdo->prepare(
    'INSERT INTO pro_payout_profiles (user_id, legal_name, tax_id_hash, iban_encrypted, iban_masked, iban_last4, status, created_at, updated_at)
     VALUES (:user_id, :legal_name, :tax_hash, :iban_enc, :iban_masked, :iban_last4, :status, NOW(), NOW())
     ON DUPLICATE KEY UPDATE
       legal_name = VALUES(legal_name), tax_id_hash = VALUES(tax_id_hash), iban_encrypted = VALUES(iban_encrypted),
       iban_masked = VALUES(iban_masked), iban_last4 = VALUES(iban_last4), status = VALUES(status), updated_at = NOW()'
);
$stmt->bindValue(':user_id', (int)$user['id'], PDO::PARAM_INT);
$stmt->bindValue(':legal_name', $values['legalName']);
$stmt->bindValue(':tax_hash', tax_id_hash($values['taxId']));
$stmt->bindValue(':iban_enc', encrypt_iban($values['iban'], $key), PDO::PARAM_LOB);
$stmt->bindValue(':iban_masked', mask_iban($values['iban']));
$stmt->bindValue(':iban_last4', iban_last4($values['iban']));
$stmt->bindValue(':status', $status);
$stmt->execute();

log_security_audit($existing === null ? 'PAYOUT_PROFILE_CREATED' : 'PAYOUT_PROFILE_UPDATED', 'USER', (string)$user['id'], [
    'iban_last4' => iban_last4($values['iban']),
    'tax_kind'   => $values['taxIdKind'],
    'status'     => $status,
]);

$row = payout_load_row($pdo, (int)$user['id']);
json_response([
    'status'  => 'ok',
    'profile' => $row === null ? null : payout_profile_payload($row),
]);
