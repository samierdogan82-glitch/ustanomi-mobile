<?php
declare(strict_types=1);

/**
 * KYC helpers for the customer -> pro switch (api/me.php action=become_pro)
 * and the admin review (api/admin/kyc.php). Pure functions, tested without a
 * DB in tests/php/kyc_test.php.
 *
 * The raw TCKN is never stored: only its SHA-256 (duplicate detection) and a
 * mask that keeps the last two digits (admin list / owner's own view).
 */

require_once __DIR__ . '/profile.php';
require_once __DIR__ . '/identity-hash.php';

/** uploaded_documents.doc_category values an application may reference. */
const KYC_DOC_CATEGORIES = ['ID_CARD', 'CERTIFICATE'];

/** Most documents one application may attach (one id card + certificates). */
const KYC_MAX_DOCUMENTS = 5;

/** Official 11-digit Turkish national id (TCKN) checksum. */
function validate_tckn_checksum(string $tckn): bool
{
    $raw = preg_replace('/\s+/', '', $tckn) ?? '';
    if (!preg_match('/^[1-9][0-9]{10}$/', $raw)) {
        return false;
    }
    $d = array_map('intval', str_split($raw));
    $d10 = (((($d[0] + $d[2] + $d[4] + $d[6] + $d[8]) * 7) - ($d[1] + $d[3] + $d[5] + $d[7])) % 10 + 10) % 10;
    return $d[9] === $d10 && $d[10] === (array_sum(array_slice($d, 0, 10)) % 10);
}

/** What goes into user_kyc_identities.tckn_sha256 (v2 keyed HMAC-SHA256). */
function tckn_hash(string $tckn, ?string $key = null): string
{
    return identity_hash($tckn, $key);
}

/** CHAR(11) mask that keeps only the last two digits: *********64. */
function tckn_masked(string $tckn): string
{
    $raw = preg_replace('/\s+/', '', $tckn) ?? '';
    return str_repeat('*', 9) . substr($raw, -2);
}

/**
 * Validates a `become_pro` payload. Name/city/handle/title rules are the
 * profile ones (validate_profile_update for MASTER); on top of that handle,
 * profession title and city are required, the TCKN must pass the checksum,
 * documentIds is 1-KYC_MAX_DOCUMENTS positive ints and escrowConsent must be
 * true.
 *
 * @param array<string,mixed> $payload
 * @return array{errors: array<string,string>, values: array<string,mixed>}
 */
function validate_become_pro(array $payload): array
{
    $base   = validate_profile_update($payload, 'MASTER');
    $errors = $base['errors'];
    $values = $base['values'];

    foreach (['handle' => 'Bir kullanıcı adı seçin.', 'professionTitle' => 'Meslek başlığı gerekli.', 'city' => 'Şehir seçin.'] as $key => $msg) {
        if (!isset($errors[$key]) && !isset($values[$key])) {
            $errors[$key] = $msg;
        }
    }

    $tckn = preg_replace('/\s+/', '', (string)($payload['tckn'] ?? '')) ?? '';
    if (!validate_tckn_checksum($tckn)) {
        $errors['tckn'] = 'Geçersiz T.C. Kimlik Numarası.';
    } else {
        $values['tckn'] = $tckn;
    }

    $ids = $payload['documentIds'] ?? null;
    if (!is_array($ids) || $ids === []) {
        $errors['documentIds'] = 'Kimlik belgenizi yükleyin.';
    } elseif (count($ids) > KYC_MAX_DOCUMENTS) {
        $errors['documentIds'] = 'En fazla ' . KYC_MAX_DOCUMENTS . ' belge eklenebilir.';
    } else {
        $clean = [];
        foreach ($ids as $id) {
            $n = is_int($id) || (is_string($id) && ctype_digit($id)) ? (int)$id : 0;
            if ($n <= 0) {
                $errors['documentIds'] = 'Belge kimliği geçersiz.';
                break;
            }
            if (!in_array($n, $clean, true)) {
                $clean[] = $n;
            }
        }
        if (!isset($errors['documentIds'])) {
            $values['documentIds'] = $clean;
        }
    }

    if (($payload['escrowConsent'] ?? false) !== true) {
        $errors['escrowConsent'] = 'KVKK metnini ve ödeme koşullarını onaylayın.';
    }

    return ['errors' => $errors, 'values' => $values];
}

/**
 * Checks the uploaded_documents rows an application references: every id
 * must exist, belong to the applicant, be ID_CARD or CERTIFICATE, and at
 * least one must be the ID_CARD. Returns null when fine, else the message.
 *
 * @param list<int> $requestedIds
 * @param list<array<string,mixed>> $rows id, uploader_user_id, doc_category
 */
function kyc_documents_error(array $requestedIds, array $rows, int $userId): ?string
{
    $seen = [];
    $hasId = false;
    foreach ($rows as $r) {
        if ((int)($r['uploader_user_id'] ?? 0) !== $userId) {
            return 'Belge size ait değil.';
        }
        if (!in_array((string)($r['doc_category'] ?? ''), KYC_DOC_CATEGORIES, true)) {
            return 'Belge türü uygun değil.';
        }
        $seen[] = (int)$r['id'];
        $hasId = $hasId || (string)$r['doc_category'] === 'ID_CARD';
    }
    foreach ($requestedIds as $id) {
        if (!in_array($id, $seen, true)) {
            return 'Belge bulunamadı.';
        }
    }
    return $hasId ? null : 'Kimlik belgesi (ID_CARD) gerekli.';
}

/** Picks the document ids to store: [idCardId, firstCertificateIdOrNull]. */
function kyc_document_slots(array $rows): array
{
    $idCard = null;
    $cert   = null;
    foreach ($rows as $r) {
        $cat = (string)($r['doc_category'] ?? '');
        if ($cat === 'ID_CARD' && $idCard === null) {
            $idCard = (int)$r['id'];
        } elseif ($cat === 'CERTIFICATE' && $cert === null) {
            $cert = (int)$r['id'];
        }
    }
    return [$idCard, $cert];
}

/**
 * user_kyc_identities.kyc_status -> what the app shows
 * (NONE / PENDING_REVIEW / APPROVED / REJECTED).
 */
function kyc_status_for_app(?string $kycStatus): string
{
    return match ($kycStatus) {
        null, ''                                   => 'NONE',
        'PENDING_REVIEW'                           => 'PENDING_REVIEW',
        'VERIFIED_ALGORITHMIC', 'NVİ_KPS_VERIFIED' => 'APPROVED',
        default                                    => 'REJECTED', // REJECTED, SUSPENDED
    };
}

/**
 * Whether this account may (re)apply: customers always, pros only after a
 * rejection or when no application exists (an approved or pending pro may not).
 *
 * @param array<string,mixed> $user users row (role)
 */
function can_apply_for_pro(array $user, ?string $kycStatus): bool
{
    if ((string)($user['role'] ?? '') === 'CUSTOMER') {
        return true;
    }
    if ((string)($user['role'] ?? '') !== 'MASTER') {
        return false;
    }
    $app = kyc_status_for_app($kycStatus);
    return $app === 'NONE' || $app === 'REJECTED';
}
