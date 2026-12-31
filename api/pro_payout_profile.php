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
function payout_load_row(PDO $pdo, int $userId, bool $lock = false): ?array
{
    $q = $pdo->prepare(
        'SELECT user_id, legal_name, tax_id_hash, tax_id_hash_v, iban_masked, iban_last4, provider, sub_merchant_key, status, updated_at,
                provider_acceptance_ref, provider_accepted_at, transfer_method
         FROM pro_payout_profiles WHERE user_id = :id LIMIT 1' . ($lock ? ' FOR UPDATE' : '')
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

foreach (['legalName', 'taxId', 'iban'] as $field) {
    if (array_key_exists($field, $payload) && !is_string($payload[$field])) {
        json_response(['status' => 'error', 'errorCode' => 'VALIDATION_ERROR',
            'message' => 'Bilgilerini metin olarak gir.',
            'errors' => [$field => 'Bu alan metin olmalı.']], 400);
    }
}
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
    log_security_audit('PAYOUT_KEY_MISSING', 'USER', (string)$user['id'], ['exception_type' => get_debug_type($ex)]);
    json_response([
        'status'    => 'error',
        'errorCode' => 'PAYOUT_KEY_MISSING',
        'message'   => 'Ödeme bilgileri şu an kaydedilemiyor; lütfen daha sonra tekrar deneyin.',
    ], 503);
}
try {
    $idKey = identity_hash_key();
} catch (RuntimeException $ex) {
    log_security_audit('IDENTITY_HASH_KEY_MISSING', 'USER', (string)$user['id'], ['exception_type' => get_debug_type($ex)]);
    json_response([
        'status'    => 'error',
        'errorCode' => 'IDENTITY_HASH_KEY_MISSING',
        'message'   => 'Ödeme bilgileri şu an kaydedilemiyor; lütfen daha sonra tekrar deneyin.',
    ], 503);
}
$newTaxHash = tax_id_hash($values['taxId'], $idKey);

$pdo      = db();
try {
    $pdo->beginTransaction();
    // Serialize retries even on first insert, before a profile row exists.
    $owner = $pdo->prepare("SELECT id FROM users WHERE id = ? AND role = 'MASTER'
        AND is_active = 1 AND is_suspended = 0 FOR UPDATE");
    $owner->execute([(int)$user['id']]);
    if (!$owner->fetchColumn()) {
        $pdo->rollBack();
        json_response(['status' => 'error', 'errorCode' => 'FORBIDDEN_ROLE',
            'message' => 'Bu işlem için etkin bir usta hesabı gerekli.'], 403);
    }
    $existing = payout_load_row($pdo, (int)$user['id'], true);
    $status   = payout_status_after_save($existing);

    // The TCKN given for payouts must be the one verified in KYC.
    if (($values['taxIdKind'] ?? '') === 'TCKN') {
        $kyc = $pdo->prepare('SELECT tckn_sha256, tckn_hash_v FROM user_kyc_identities WHERE user_id = :u ORDER BY id DESC LIMIT 1');
        $kyc->execute([':u' => (int)$user['id']]);
        $kycRow = $kyc->fetch();
        if (is_array($kycRow) && is_string($kycRow['tckn_sha256'] ?? null)) {
            $expectedKycHash = (int)($kycRow['tckn_hash_v'] ?? IDENTITY_HASH_VERSION) === IDENTITY_HASH_LEGACY_VERSION
                ? identity_legacy_hash($values['taxId'])
                : $newTaxHash;
            if (!hash_equals($kycRow['tckn_sha256'], $expectedKycHash)) {
                $pdo->rollBack();
                json_response(['status' => 'error', 'errorCode' => 'TAX_ID_MISMATCH',
                    'message' => 'T.C. Kimlik No, kimlik doğrulamanızdakiyle aynı olmalı.'], 400);
            }
        }
    }

    // K18: changing where money goes while money is on its way is refused (an
    // account takeover would redirect it); any change is told to the owner.
    if ($existing !== null) {
        $old = $pdo->prepare('SELECT iban_encrypted FROM pro_payout_profiles WHERE user_id = :u');
        $old->execute([':u' => (int)$user['id']]);
        $blob = $old->fetchColumn();
        $oldIban = decrypt_iban((string)$blob, $key);
        $existingTaxCompare = (int)($existing['tax_id_hash_v'] ?? IDENTITY_HASH_VERSION) === IDENTITY_HASH_LEGACY_VERSION
            ? identity_legacy_hash($values['taxId'])
            : $newTaxHash;
        $same = hash_equals($oldIban, $values['iban'])
            && hash_equals((string)$existing['tax_id_hash'], $existingTaxCompare)
            && $existing['legal_name'] === $values['legalName'];
        if ($same) {
            // An ambiguous HTTP retry must not clear an existing provider binding.
            $pdo->commit();
            json_response(['status' => 'ok', 'profile' => payout_profile_payload($existing)]);
        }
        $inFlight = $pdo->prepare("SELECT
              (SELECT COUNT(*) FROM service_requests WHERE master_id = :u1 AND escrow_status IN ('FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'DISPUTED'))
            + (SELECT COUNT(*) FROM escrow_transactions t JOIN service_requests r ON r.id = t.service_request_id
                 LEFT JOIN payout_batches b ON b.id = t.payout_batch_id
               WHERE r.master_id = :u2 AND t.status = 'RELEASED_TO_MASTER' AND (t.payout_batch_id IS NULL OR b.status <> 'PAID'))");
        $inFlight->execute([':u1' => (int)$user['id'], ':u2' => (int)$user['id']]);
        if ((int)$inFlight->fetchColumn() > 0) {
            $pdo->rollBack();
            log_security_audit('PAYOUT_CHANGE_BLOCKED', 'USER', (string)$user['id'], ['iban_last4' => iban_last4($values['iban'])]);
            json_response(['status' => 'error', 'errorCode' => 'PAYOUT_CHANGE_LOCKED',
                'message' => 'PayTR\'de bekleyen veya aktarım aşamasında olan bir ödeme varsa hesap sahibi, IBAN ve vergi bilgileri değiştirilemez. Destekle iletişime geçin.'], 409);
        }
    }

    $stmt = $pdo->prepare(
        'INSERT INTO pro_payout_profiles (user_id, legal_name, tax_id_hash, tax_id_hash_v, iban_encrypted, iban_masked, iban_last4, status, created_at, updated_at)
         VALUES (:user_id, :legal_name, :tax_hash, 2, :iban_enc, :iban_masked, :iban_last4, :status, NOW(), NOW())
         ON DUPLICATE KEY UPDATE
           legal_name = VALUES(legal_name), tax_id_hash = VALUES(tax_id_hash), tax_id_hash_v = 2, iban_encrypted = VALUES(iban_encrypted),
           provider_acceptance_ref = NULL, provider_accepted_at = NULL, transfer_method = NULL,
           iban_masked = VALUES(iban_masked), iban_last4 = VALUES(iban_last4), status = VALUES(status), updated_at = NOW()'
    );
    $stmt->bindValue(':user_id', (int)$user['id'], PDO::PARAM_INT);
    $stmt->bindValue(':legal_name', $values['legalName']);
    $stmt->bindValue(':tax_hash', $newTaxHash);
    $stmt->bindValue(':iban_enc', encrypt_iban($values['iban'], $key), PDO::PARAM_LOB);
    $stmt->bindValue(':iban_masked', mask_iban($values['iban']));
    $stmt->bindValue(':iban_last4', iban_last4($values['iban']));
    $stmt->bindValue(':status', $status);
    $stmt->execute();
    if ($existing !== null) {
        require_once __DIR__ . '/../includes/notifications.php';
        notify_user($pdo, (int)$user['id'], 'SYSTEM', 'Ödeme bilgin değiştirildi',
            'Ödeme hesabın güncellendi. Sen yapmadıysan hemen destekle iletişime geç.', '/profile/payout');
    }

    log_security_audit($existing === null ? 'PAYOUT_PROFILE_CREATED' : 'PAYOUT_PROFILE_UPDATED', 'USER', (string)$user['id'], [
        'iban_last4' => iban_last4($values['iban']),
        'tax_kind'   => $values['taxIdKind'],
        'status'     => $status,
    ]);

    $row = payout_load_row($pdo, (int)$user['id']);
    if ($row === null) {
        throw new RuntimeException('Payout save not confirmed');
    }
    $pdo->commit();
} catch (Throwable $failure) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    log_security_audit('PAYOUT_PROFILE_WRITE_FAILED', 'USER', (string)$user['id'],
        ['exception_type' => get_debug_type($failure)]);
    json_response(['status' => 'error', 'errorCode' => 'PAYOUT_UNAVAILABLE',
        'message' => 'Ödeme bilgileri kaydedilemedi. Daha sonra tekrar dene.'], 503);
}
json_response(['status' => 'ok', 'profile' => payout_profile_payload($row)]);
