<?php
declare(strict_types=1);

/**
 * TG-01 fail-closed feature-flag registry.
 *
 * Risky / commercial / deferred capabilities default to OFF (false / 0) and
 * require explicit environment activation after founder approval. Existing
 * social features remain active per Master Control decision (§7).
 * Unknown keys always fail closed (false).
 */

const USTANOMI_FEATURE_FLAG_HARD_CLOSED_KEYS = [
    'otomatik_iptal_bedeli',
    'kosullu_iptal_masrafi',
];

const USTANOMI_FEATURE_FLAG_RISKY_KEYS = [
    'gercek_odeme',
    'otomatik_aktarim',
    'otomatik_iptal_bedeli',
    'kosullu_iptal_masrafi',
    'asamali_odeme_test',
    'sablon_motoru',
    'canli_yayin',
    'hediye_jeton',
    'magaza_urun',
    'goruntulu_gorusme',
];

const USTANOMI_FEATURE_FLAG_DEFAULTS = [
    // Risky / gated (fail-closed)
    'gercek_odeme' => false,
    'otomatik_aktarim' => false,
    'otomatik_iptal_bedeli' => false,
    'kosullu_iptal_masrafi' => false,
    'asamali_odeme_test' => false,
    'sablon_motoru' => false,
    'canli_yayin' => false,
    'hediye_jeton' => false,
    'magaza_urun' => false,
    'goruntulu_gorusme' => false,
    // Existing active social & marketplace core (preserved)
    'kisisel_akis' => true,
    'takipci_sayisi' => true,
    'begeni' => true,
    'tepki' => true,
    'acik_yorum' => true,
    'magaza_hizmet_paketi' => true,
    'kaydet' => true,
    'paylas' => true,
    'is_videosu' => true,
];

function feature_flag_risky_keys(): array
{
    return USTANOMI_FEATURE_FLAG_RISKY_KEYS;
}

function feature_flag_parse_bool(mixed $raw): ?bool
{
    if (is_bool($raw)) {
        return $raw;
    }
    if (is_int($raw)) {
        return $raw === 1 ? true : ($raw === 0 ? false : null);
    }
    if (!is_string($raw)) {
        return null;
    }
    return match (strtolower(trim($raw))) {
        '1', 'true', 'on', 'yes' => true,
        '0', 'false', 'off', 'no' => false,
        default => null,
    };
}

/**
 * Resolves a boolean feature flag. Unknown keys, hard-closed constants, or invalid values fail closed.
 *
 * @param array<string, mixed>|null $overrides Deterministic test overrides.
 */
function feature_flag_enabled(string $key, ?array $overrides = null): bool
{
    if (!array_key_exists($key, USTANOMI_FEATURE_FLAG_DEFAULTS)) {
        return false;
    }
    if (in_array($key, USTANOMI_FEATURE_FLAG_HARD_CLOSED_KEYS, true)) {
        return false;
    }
    if ($overrides !== null && array_key_exists($key, $overrides)) {
        $parsed = feature_flag_parse_bool($overrides[$key]);
        return $parsed ?? false;
    }
    $env = getenv('USTANOMI_FLAG_' . strtoupper($key));
    if ($env !== false) {
        $parsed = feature_flag_parse_bool($env);
        return $parsed ?? false;
    }
    return (bool)USTANOMI_FEATURE_FLAG_DEFAULTS[$key];
}

/**
 * Full snapshot safe to expose to the mobile client (no secrets).
 *
 * @param array<string, mixed>|null $overrides Deterministic test overrides.
 * @return array<string, bool>
 */
function feature_flags_snapshot(?array $overrides = null): array
{
    $out = [];
    foreach (array_keys(USTANOMI_FEATURE_FLAG_DEFAULTS) as $key) {
        $out[$key] = feature_flag_enabled($key, $overrides);
    }
    return $out;
}
