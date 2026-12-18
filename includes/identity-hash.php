<?php
declare(strict_types=1);

/**
 * Keyed HMAC-SHA256 hashing for Turkish tax/identity numbers (TCKN / VKN).
 *
 * Uses chained HMAC-SHA256 over the unsalted v1 SHA-256 hex digest:
 *   identity_hash_v1(raw)          = sha256(digits(raw))
 *   identity_hash_upgrade(v1Hex)   = hmac_sha256(v1Hex, USTANOMI_ID_HASH_KEY)
 *   identity_hash(raw)             = identity_hash_upgrade(identity_hash_v1(raw))
 *
 * Because raw TCKN/VKN values are never persisted, existing v1 rows can be
 * upgraded in-place inside the database without any plaintext export.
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

/** Unkeyed legacy v1 SHA-256 hex digest — used only for v1->v2 upgrade and transition lookup. */
function identity_hash_v1(string $raw): string
{
    return hash('sha256', identity_digits($raw));
}

/** Alias kept for transition callers (api/me.php, api/pro_payout_profile.php). */
function identity_legacy_hash(string $raw): string
{
    return identity_hash_v1($raw);
}

/** Upgrades a 64-char lowercase hex v1 digest to v2 via HMAC-SHA256. */
function identity_hash_upgrade(string $v1Hex, ?string $key = null): string
{
    $v1Hex = strtolower(trim($v1Hex));
    if (preg_match('/^[a-f0-9]{64}$/D', $v1Hex) !== 1) {
        throw new InvalidArgumentException('v1 identity hash must be a 64-char lowercase hex digest.');
    }
    $secret = $key ?? identity_hash_key();
    if (strlen($secret) !== 32) {
        throw new RuntimeException(IDENTITY_HASH_KEY_ENV . ' anahtarı tam 32 bayt olmalı.');
    }
    return hash_hmac('sha256', $v1Hex, $secret);
}

/** Keyed v2 HMAC-SHA256 stored in user_kyc_identities and pro_payout_profiles. */
function identity_hash(string $raw, ?string $key = null): string
{
    return identity_hash_upgrade(identity_hash_v1($raw), $key);
}

/**
 * In-place v1 -> v2 upgrade directly from stored v1 SHA-256 hex digests (zero plaintext input/output).
 *
 * @return array{ok:bool, apply:bool, kyc_v1:int, payout_v1:int, kyc_upgraded:int, payout_upgraded:int, remaining_v1:int, collision_user_ids:list<int>}
 */
function identity_upgrade_v1_rows(PDO $pdo, string $key, bool $apply = false): array
{
    if (strlen($key) !== 32) {
        throw new RuntimeException(IDENTITY_HASH_KEY_ENV . ' anahtarı tam 32 bayt olmalı.');
    }

    $kycRows = $pdo->query('SELECT id, user_id, tckn_sha256 FROM user_kyc_identities WHERE tckn_hash_v = 1 ORDER BY id ASC')->fetchAll();
    $payoutRows = $pdo->query('SELECT user_id, tax_id_hash FROM pro_payout_profiles WHERE tax_id_hash_v = 1 ORDER BY user_id ASC')->fetchAll();

    $stats = [
        'ok'                 => true,
        'apply'              => $apply,
        'kyc_v1'             => count($kycRows),
        'payout_v1'          => count($payoutRows),
        'kyc_upgraded'       => 0,
        'payout_upgraded'    => 0,
        'remaining_v1'       => count($kycRows) + count($payoutRows),
        'collision_user_ids' => [],
    ];

    // Pre-check UNIQUE collisions in user_kyc_identities (both dry-run and apply).
    $existingV2Stmt = $pdo->prepare('SELECT user_id FROM user_kyc_identities WHERE tckn_sha256 = :h AND id <> :id LIMIT 1');
    $seenTarget = [];
    $kycPlan = [];
    foreach ($kycRows as $row) {
        $id = (int)$row['id'];
        $uid = (int)$row['user_id'];
        $v2 = identity_hash_upgrade((string)$row['tckn_sha256'], $key);
        if (isset($seenTarget[$v2])) {
            $stats['ok'] = false;
            $stats['collision_user_ids'] = array_values(array_unique(array_merge($stats['collision_user_ids'], [$seenTarget[$v2], $uid])));
            continue;
        }
        $existingV2Stmt->execute([':h' => $v2, ':id' => $id]);
        $conflictUid = $existingV2Stmt->fetchColumn();
        if ($conflictUid !== false) {
            $stats['ok'] = false;
            $stats['collision_user_ids'] = array_values(array_unique(array_merge($stats['collision_user_ids'], [(int)$conflictUid, $uid])));
            continue;
        }
        $seenTarget[$v2] = $uid;
        $kycPlan[] = ['id' => $id, 'hash' => $v2];
    }

    if (!$stats['ok'] || !$apply || ($kycRows === [] && $payoutRows === [])) {
        return $stats;
    }

    $ownTx = !$pdo->inTransaction();
    if ($ownTx) {
        $pdo->beginTransaction();
    }
    try {
        $updKyc = $pdo->prepare('UPDATE user_kyc_identities SET tckn_sha256 = :h, tckn_hash_v = 2 WHERE id = :id AND tckn_hash_v = 1');
        foreach ($kycPlan as $item) {
            $updKyc->execute([':h' => $item['hash'], ':id' => $item['id']]);
            $stats['kyc_upgraded'] += $updKyc->rowCount();
        }

        $updPay = $pdo->prepare('UPDATE pro_payout_profiles SET tax_id_hash = :h, tax_id_hash_v = 2 WHERE user_id = :uid AND tax_id_hash_v = 1');
        foreach ($payoutRows as $row) {
            $v2 = identity_hash_upgrade((string)$row['tax_id_hash'], $key);
            $updPay->execute([':h' => $v2, ':uid' => (int)$row['user_id']]);
            $stats['payout_upgraded'] += $updPay->rowCount();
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

    $remKyc = (int)$pdo->query('SELECT COUNT(*) FROM user_kyc_identities WHERE tckn_hash_v = 1')->fetchColumn();
    $remPay = (int)$pdo->query('SELECT COUNT(*) FROM pro_payout_profiles WHERE tax_id_hash_v = 1')->fetchColumn();
    $stats['remaining_v1'] = $remKyc + $remPay;
    return $stats;
}
