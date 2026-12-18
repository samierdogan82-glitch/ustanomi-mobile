<?php
declare(strict_types=1);

/**
 * Keyed HMAC-SHA256 hashing for Turkish tax/identity numbers (TCKN / VKN).
 *
 * Replaces raw SHA-256 over the 10-11 digit space so a database dump alone
 * cannot be brute-forced against the small numeric domain. Existing rows carry
 * tckn_hash_v / tax_id_hash_v = 1 (legacy unsalted SHA-256) until upgraded by
 * scripts/upgrade-identity-hash.php; all new writes use version 2 (HMAC).
 */

const IDENTITY_HASH_KEY_ENV        = 'USTANOMI_ID_HASH_KEY';
const IDENTITY_HASH_VERSION        = 2;
const IDENTITY_HASH_LEGACY_VERSION = 1;

function identity_digits(string $raw): string
{
    return preg_replace('/\s+/', '', $raw) ?? '';
}

/**
 * Decodes the 32-byte HMAC secret from USTANOMI_ID_HASH_KEY.
 *
 * @throws RuntimeException
 */
function identity_hash_key(?string $base64 = null): string
{
    $base64 ??= getenv(IDENTITY_HASH_KEY_ENV) ?: '';
    if ($base64 === '') {
        throw new RuntimeException(
            IDENTITY_HASH_KEY_ENV . ' tanımlı değil: ustanomi.env dosyasına base64 kodlu 32 baytlık bir anahtar ekleyin.'
        );
    }
    $key = base64_decode($base64, true);
    if ($key === false || strlen($key) !== 32) {
        throw new RuntimeException(IDENTITY_HASH_KEY_ENV . ' geçersiz: base64 kodlu tam 32 bayt olmalı.');
    }
    return $key;
}

/** Unkeyed legacy v1 digest — used only for v1->v2 lookup and migration. */
function identity_legacy_hash(string $raw): string
{
    return hash('sha256', identity_digits($raw));
}

/** Keyed v2 HMAC-SHA256 stored in user_kyc_identities and pro_payout_profiles. */
function identity_hash(string $raw, ?string $key = null): string
{
    $secret = $key ?? identity_hash_key();
    if (strlen($secret) !== 32) {
        throw new RuntimeException(IDENTITY_HASH_KEY_ENV . ' anahtarı tam 32 bayt olmalı.');
    }
    return hash_hmac('sha256', identity_digits($raw), $secret);
}

/**
 * Reports or upgrades v1 identity hashes to v2 HMAC-SHA256 without echoing PII.
 * $rawByUserId values may be a string (TCKN/VKN) or ['tckn' => ..., 'taxId' => ...].
 *
 * @param array<int|string, string|array<string,string>> $rawByUserId
 * @return array{apply:bool, kyc_v1:int, payout_v1:int, kyc_upgraded:int, payout_upgraded:int, skipped:int, mismatches:int}
 */
function identity_upgrade_v1_rows(PDO $pdo, array $rawByUserId, string $key, bool $apply = false): array
{
    if (strlen($key) !== 32) {
        throw new RuntimeException(IDENTITY_HASH_KEY_ENV . ' anahtarı tam 32 bayt olmalı.');
    }

    $kycRows = $pdo->query('SELECT id, user_id, tckn_sha256 FROM user_kyc_identities WHERE tckn_hash_v = 1 ORDER BY id ASC')->fetchAll();
    $payoutRows = $pdo->query('SELECT user_id, tax_id_hash FROM pro_payout_profiles WHERE tax_id_hash_v = 1 ORDER BY user_id ASC')->fetchAll();

    $stats = [
        'apply'           => $apply,
        'kyc_v1'          => count($kycRows),
        'payout_v1'       => count($payoutRows),
        'kyc_upgraded'    => 0,
        'payout_upgraded' => 0,
        'skipped'         => 0,
        'mismatches'      => 0,
    ];

    if (!$apply || ($kycRows === [] && $payoutRows === [])) {
        return $stats;
    }

    $resolveRaw = static function (int $uid, string $kind) use ($rawByUserId): ?string {
        $entry = $rawByUserId[$uid] ?? $rawByUserId[(string)$uid] ?? null;
        if (is_string($entry)) {
            $digits = identity_digits($entry);
            return $digits !== '' ? $digits : null;
        }
        if (is_array($entry) && isset($entry[$kind]) && is_string($entry[$kind])) {
            $digits = identity_digits($entry[$kind]);
            return $digits !== '' ? $digits : null;
        }
        return null;
    };

    $ownTx = !$pdo->inTransaction();
    if ($ownTx) {
        $pdo->beginTransaction();
    }
    try {
        $updKyc = $pdo->prepare('UPDATE user_kyc_identities SET tckn_sha256 = :h, tckn_hash_v = 2 WHERE id = :id AND tckn_hash_v = 1');
        foreach ($kycRows as $row) {
            $uid = (int)$row['user_id'];
            $raw = $resolveRaw($uid, 'tckn');
            if ($raw === null) {
                $stats['skipped']++;
                continue;
            }
            if (!hash_equals((string)$row['tckn_sha256'], identity_legacy_hash($raw))) {
                $stats['mismatches']++;
                continue;
            }
            $updKyc->execute([':h' => identity_hash($raw, $key), ':id' => (int)$row['id']]);
            if ($updKyc->rowCount() > 0) {
                $stats['kyc_upgraded']++;
            }
        }

        $updPay = $pdo->prepare('UPDATE pro_payout_profiles SET tax_id_hash = :h, tax_id_hash_v = 2 WHERE user_id = :uid AND tax_id_hash_v = 1');
        foreach ($payoutRows as $row) {
            $uid = (int)$row['user_id'];
            $raw = $resolveRaw($uid, 'taxId') ?? $resolveRaw($uid, 'tckn');
            if ($raw === null) {
                $stats['skipped']++;
                continue;
            }
            if (!hash_equals((string)$row['tax_id_hash'], identity_legacy_hash($raw))) {
                $stats['mismatches']++;
                continue;
            }
            $updPay->execute([':h' => identity_hash($raw, $key), ':uid' => $uid]);
            if ($updPay->rowCount() > 0) {
                $stats['payout_upgraded']++;
            }
        }

        if ($ownTx) {
            $pdo->commit();
        }
    } catch (Throwable $e) {
        if ($ownTx && $pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }

    return $stats;
}
