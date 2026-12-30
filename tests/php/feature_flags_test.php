<?php
declare(strict_types=1);

// Run: php tests/php/feature_flags_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/feature-flags.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// Risky flags MUST fail closed by default.
foreach (feature_flag_risky_keys() as $risky) {
    check("risky flag '$risky' defaults to false", feature_flag_enabled($risky, []) === false);
}

// Hard-closed cancellation fee flags CANNOT be enabled even via override (UC-G-01 §9.1).
check('otomatik_iptal_bedeli stays hard-closed even with override', feature_flag_enabled('otomatik_iptal_bedeli', ['otomatik_iptal_bedeli' => true]) === false);
check('kosullu_iptal_masrafi stays hard-closed even with override', feature_flag_enabled('kosullu_iptal_masrafi', ['kosullu_iptal_masrafi' => true]) === false);

// Removed legacy keys fail closed (UC-G-01 §9.1).
check('removed iptal_bedeli_kurus key is not exposed', !array_key_exists('iptal_bedeli_kurus', feature_flags_snapshot([])));
check('removed belge_zorunlu_boya key fails closed', feature_flag_enabled('belge_zorunlu_boya', ['belge_zorunlu_boya' => true]) === false);
check('removed belge_zorunlu_klima key fails closed', feature_flag_enabled('belge_zorunlu_klima', ['belge_zorunlu_klima' => true]) === false);

// New gated flags default to false (UC-G-01 §9.1).
check('asamali_odeme_test defaults to false', feature_flag_enabled('asamali_odeme_test', []) === false);
check('sablon_motoru defaults to false', feature_flag_enabled('sablon_motoru', []) === false);

// Existing active social & marketplace capabilities remain active by default.
foreach (['kisisel_akis', 'takipci_sayisi', 'begeni', 'tepki', 'acik_yorum', 'magaza_hizmet_paketi', 'kaydet', 'paylas', 'is_videosu'] as $active) {
    check("core/social flag '$active' remains true", feature_flag_enabled($active, []) === true);
}

// Fail-closed on unknown keys or invalid values.
check('unknown flag fails closed', feature_flag_enabled('bilinmeyen_ozellik', ['bilinmeyen_ozellik' => true]) === false);
check('malformed risky flag fails closed', feature_flag_enabled('gercek_odeme', ['gercek_odeme' => 'maybe']) === false);
check('explicit override enables non-hard-closed flag', feature_flag_enabled('gercek_odeme', ['gercek_odeme' => true]) === true);

// Snapshot contains all expected keys.
$snap = feature_flags_snapshot([]);
check('snapshot exposes defaults for risky + UC-G-01 flags',
    $snap['gercek_odeme'] === false
    && $snap['otomatik_aktarim'] === false
    && $snap['otomatik_iptal_bedeli'] === false
    && $snap['kosullu_iptal_masrafi'] === false
    && $snap['asamali_odeme_test'] === false
    && $snap['sablon_motoru'] === false
    && $snap['begeni'] === true);

// Endpoint and REF auto-release safeguard source checks (UC-G-01 §3.15 & §9.1).
$api = (string)file_get_contents(__DIR__ . '/../../api/feature_flags.php');
check('api/feature_flags.php is GET-only and uses feature_flags_snapshot',
    str_contains($api, '!== \'GET\'') && str_contains($api, 'feature_flags_snapshot()'));

$cron = (string)file_get_contents(__DIR__ . '/../../scripts/escrow-auto-release.php');
check('escrow-auto-release.php preserves REF cce926b safety (no RELEASED_TO_MASTER or CUSTOMER_APPROVED_RELEASED; no flag can enable payout)',
    !str_contains($cron, 'RELEASED_TO_MASTER')
    && !str_contains($cron, 'CUSTOMER_APPROVED_RELEASED')
    && !str_contains($cron, "feature_flag_enabled('otomatik_aktarim')"));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
