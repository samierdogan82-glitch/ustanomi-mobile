<?php
declare(strict_types=1);

/**
 * Pro payout profile helpers (api/pro_payout_profile.php, the offer gate in
 * api/pro_offers.php). Pure functions, tested without a DB in
 * tests/php/payout_test.php.
 *
 * The raw IBAN is stored only AES-256-GCM encrypted under USTANOMI_PAYOUT_KEY
 * (base64 of 32 random bytes, see docs/DEPLOY_CYBERPANEL.md); the API only
 * ever returns the mask and the last four digits. The TCKN/VKN is kept as a
 * SHA-256 hash, like the KYC identity.
 */

require_once __DIR__ . '/kyc.php';
require_once __DIR__ . '/runtime-environment.php';

/** Env var that holds the base64 32-byte AES key. */
require_once __DIR__ . '/identity-hash.php';

const PAYOUT_KEY_ENV = 'USTANOMI_PAYOUT_KEY';

/** pro_payout_profiles.status values that allow bidding. */
const PAYOUT_READY_STATUSES = ['READY', 'ACTIVE'];

/** pro_payout_profiles.provider values. */
const PAYOUT_PROVIDERS = ['NONE', 'IYZICO', 'PAYTR'];

const PAYOUT_LEGAL_NAME_MIN = 3;
const PAYOUT_LEGAL_NAME_MAX = 150;

/** Upper-case, no whitespace: what is validated, hashed and encrypted. */
function normalize_iban(string $raw): string
{
    return strtoupper(preg_replace('/\s+/', '', $raw) ?? '');
}

/**
 * Turkish IBAN: TR + 2 check digits + 22 digits (26 chars) and the ISO 13616
 * mod-97 check, computed digit by digit so no bcmath/gmp is needed.
 */
function validate_turkish_iban(string $raw): bool
{
    $iban = normalize_iban($raw);
    if (!preg_match('/^TR[0-9]{24}$/', $iban)) {
        return false;
    }
    $rearranged = substr($iban, 4) . substr($iban, 0, 4);
    $numeric    = '';
    foreach (str_split($rearranged) as $ch) {
        $numeric .= ctype_alpha($ch) ? (string)(ord($ch) - 55) : $ch;
    }
    $remainder = 0;
    foreach (str_split($numeric) as $digit) {
        $remainder = ($remainder * 10 + (int)$digit) % 97;
    }
    return $remainder === 1;
}

/** Tax number of a company (VKN): 10 digits with the GİB check digit (mirror of UstanomiDomain.validateTurkishVkn). */
function validate_vkn(string $raw): bool
{
    $digits = preg_replace('/\s+/', '', $raw) ?? '';
    if (preg_match('/^[0-9]{10}$/', $digits) !== 1) {
        return false;
    }
    $d = array_map('intval', str_split($digits));
    $sum = 0;
    for ($i = 0; $i < 9; $i++) {
        $tmp = ($d[$i] + (9 - $i)) % 10;
        if ($tmp === 0) {
            continue;
        }
        $powMod = ($tmp * (1 << (9 - $i))) % 9;
        $sum += $powMod === 0 ? 9 : $powMod;
    }
    return $d[9] === (10 - ($sum % 10)) % 10;
}

/**
 * TCKN (11 digits, official checksum) or VKN (10 digits). Returns the kind
 * ('TCKN' / 'VKN') or null when neither.
 */
function tax_id_kind(string $raw): ?string
{
    $digits = preg_replace('/\s+/', '', $raw) ?? '';
    if (validate_vkn($digits)) {
        return 'VKN';
    }
    return validate_tckn_checksum($digits) ? 'TCKN' : null;
}

/** What goes into pro_payout_profiles.tax_id_hash (v2 keyed HMAC-SHA256). */
function tax_id_hash(string $raw, ?string $key = null): string
{
    return identity_hash($raw, $key);
}

/** TR33 + 18 stars + last four digits (26 chars, same length as the IBAN). */
function mask_iban(string $raw): string
{
    $iban = normalize_iban($raw);
    $n    = strlen($iban);
    if ($n <= 8) {
        return str_repeat('*', $n);
    }
    return substr($iban, 0, 4) . str_repeat('*', $n - 8) . substr($iban, -4);
}

function iban_last4(string $raw): string
{
    return substr(normalize_iban($raw), -4);
}

/**
 * Decodes the AES key from USTANOMI_PAYOUT_KEY. The message names the env
 * var so a missing key on a fresh server is diagnosed from the log at once.
 *
 * @throws RuntimeException
 */
function payout_encryption_key(?string $base64 = null): string
{
    $base64 ??= getenv(PAYOUT_KEY_ENV) ?: '';
    if ($base64 === '') {
        throw new RuntimeException(PAYOUT_KEY_ENV . ' tanımlı değil: ustanomi.env dosyasına base64 32 baytlık bir anahtar ekleyin.');
    }
    $key = base64_decode($base64, true);
    if ($key === false || strlen($key) !== 32) {
        throw new RuntimeException(PAYOUT_KEY_ENV . ' geçersiz: base64 kodlu tam 32 bayt olmalı.');
    }
    return $key;
}

/**
 * AES-256-GCM: returns nonce (12) . tag (16) . ciphertext as raw bytes for
 * the VARBINARY(255) column. A fresh random nonce per call, so two saves of
 * the same IBAN never produce the same blob.
 */
function encrypt_iban(string $iban, ?string $key = null): string
{
    $key   = $key ?? payout_encryption_key();
    $nonce = random_bytes(12);
    $tag   = '';
    $ct    = openssl_encrypt(normalize_iban($iban), 'aes-256-gcm', $key, OPENSSL_RAW_DATA, $nonce, $tag, '', 16);
    if ($ct === false) {
        throw new RuntimeException('IBAN şifrelenemedi.');
    }
    return $nonce . $tag . $ct;
}

/**
 * Inverse of encrypt_iban. Throws on a tampered blob or the wrong key (GCM
 * tag mismatch) instead of returning garbage.
 *
 * @throws RuntimeException
 */
function decrypt_iban(string $blob, ?string $key = null): string
{
    $key = $key ?? payout_encryption_key();
    if (strlen($blob) < 28) {
        throw new RuntimeException('Şifreli IBAN verisi bozuk.');
    }
    $plain = openssl_decrypt(substr($blob, 28), 'aes-256-gcm', $key, OPENSSL_RAW_DATA, substr($blob, 0, 12), substr($blob, 12, 16));
    if ($plain === false) {
        throw new RuntimeException('Şifreli IBAN doğrulanamadı (anahtar veya veri hatalı).');
    }
    return $plain;
}

/**
 * Validates the POST body of pro_payout_profile.php.
 *
 * @param array<string,mixed> $payload legalName, taxId, iban
 * @return array{errors: array<string,string>, values: array{legalName?: string, taxId?: string, taxIdKind?: string, iban?: string}}
 */
function validate_payout_payload(array $payload): array
{
    $errors = [];
    $values = [];

    $name = trim(preg_replace('/\s+/u', ' ', (string)($payload['legalName'] ?? '')) ?? '');
    $len  = mb_strlen($name);
    if ($len < PAYOUT_LEGAL_NAME_MIN) {
        $errors['legalName'] = 'Ad soyad veya unvan en az ' . PAYOUT_LEGAL_NAME_MIN . ' karakter olmalı.';
    } elseif ($len > PAYOUT_LEGAL_NAME_MAX) {
        $errors['legalName'] = 'Ad soyad veya unvan en fazla ' . PAYOUT_LEGAL_NAME_MAX . ' karakter olabilir.';
    } else {
        $values['legalName'] = $name;
    }

    $taxId = preg_replace('/\s+/', '', (string)($payload['taxId'] ?? '')) ?? '';
    $kind  = tax_id_kind($taxId);
    if ($kind === null) {
        $errors['taxId'] = 'Geçerli bir T.C. Kimlik No (11 hane) veya Vergi No (10 hane) girin.';
    } else {
        $values['taxId']     = $taxId;
        $values['taxIdKind'] = $kind;
    }

    $iban = normalize_iban((string)($payload['iban'] ?? ''));
    if (!validate_turkish_iban($iban)) {
        $errors['iban'] = 'Geçerli bir TR IBAN girin (TR ile başlayan 26 karakter).';
    } else {
        $values['iban'] = $iban;
    }

    return ['errors' => $errors, 'values' => $values];
}

/** Local form completeness alone cannot authorize a real collection or a bank file. */
function payout_ready(?array $row): bool
{
    return $row !== null && in_array((string)($row['status'] ?? ''), PAYOUT_READY_STATUSES, true);
}

function payout_test_mode(): bool
{
    return local_environment() && strtolower(trim((string)getenv('USTANOMI_PAYMENT_PROVIDER'))) === 'fake'
        && getenv('ALLOW_FAKE_GATEWAY') === '1';
}

/** Only the bank-file route has an implementation. Acceptance comes from a trusted server record. */
function payout_live_binding(?array $row): ?string
{
    $key = trim((string)($row['sub_merchant_key'] ?? ''));
    $ref = trim((string)($row['provider_acceptance_ref'] ?? ''));
    $at = (string)($row['provider_accepted_at'] ?? '');
    if (($row['status'] ?? '') !== 'ACTIVE' || ($row['provider'] ?? '') !== 'PAYTR'
        || ($row['transfer_method'] ?? '') !== 'BANK_FILE' || $key === '' || $ref === ''
        || preg_match('/^IYZ-SM-/i', $key) || $at === '' || $at === '0000-00-00 00:00:00'
        || $at > gmdate('Y-m-d H:i:s') || (int)($row['user_id'] ?? 0) <= 0) {
        return null;
    }
    return hash('sha256', json_encode([(int)$row['user_id'], 'PAYTR', $key, $ref, $at, 'BANK_FILE'], JSON_THROW_ON_ERROR));
}

function payout_live_mode(): bool
{
    return runtime_environment() === 'production' && strtolower(trim((string)getenv('USTANOMI_PAYMENT_PROVIDER'))) === 'paytr'
        && getenv('PAYTR_TEST_MODE') === '0' && getenv('ALLOW_FAKE_GATEWAY') !== '1';
}

function payout_eligible(?array $row, ?string $offerKey = null): bool
{
    if (!payout_ready($row) || (!payout_test_mode() && !(payout_live_mode() && payout_live_binding($row) !== null))) {
        return false;
    }
    return $offerKey === null || hash_equals(payout_sub_merchant_key($row, (int)$row['user_id']), $offerKey);
}

/**
 * Status after a (re)save: no provider yet -> READY at once; a pro already
 * handed to iyzico/PayTR must be re-synced, so PROVIDER_PENDING.
 */
function payout_status_after_save(?array $existing): string
{
    $provider = (string)($existing['provider'] ?? 'NONE');
    return $provider === 'NONE' || $provider === '' ? 'READY' : 'PROVIDER_PENDING';
}

/**
 * pro_offers.sub_merchant_id for a new offer: the provider's key once the
 * profile has one, else the legacy placeholder.
 * TODO(Package 3): drop the placeholder once iyzico/PayTR onboarding
 * (provider != NONE, sub_merchant_key set) is live for every pro.
 */
function payout_sub_merchant_key(?array $row, int $userId): string
{
    $provider = (string)($row['provider'] ?? 'NONE');
    $key      = trim((string)($row['sub_merchant_key'] ?? ''));
    if ($provider !== 'NONE' && $provider !== '' && $key !== '') {
        return $key;
    }
    return 'IYZ-SM-' . $userId;
}

/**
 * The `profile` object the API returns: masked data only, never the IBAN,
 * never the tax id.
 *
 * @param array<string,mixed> $row pro_payout_profiles row
 * @return array<string,mixed>
 */
function payout_profile_payload(array $row): array
{
    return [
        'legalName'  => e((string)($row['legal_name'] ?? '')),
        'ibanMasked' => e((string)($row['iban_masked'] ?? '')),
        'ibanLast4'  => e((string)($row['iban_last4'] ?? '')),
        'provider'   => (string)($row['provider'] ?? 'NONE'),
        'status'     => payout_ready($row) && !payout_eligible($row) ? 'PROVIDER_PENDING' : (string)($row['status'] ?? 'DRAFT'),
        'ready'      => payout_eligible($row),
        'updatedAt'  => isset($row['updated_at']) ? (string)$row['updated_at'] : null,
    ];
}
