<?php

declare(strict_types=1);

// Run: php tests/php/payout_batch_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/payout_batch.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$key = str_repeat('k', 32);
$decrypt = static fn(string $blob): string => decrypt_iban($blob, $key);
$iban2 = 'TR330006100519786457841326';
$profiles = [
    2 => ['legal_name' => 'Usta Bir', 'iban_encrypted' => encrypt_iban($iban2, $key), 'status' => 'READY'],
    3 => ['legal_name' => '=HYPERLINK("x")', 'iban_encrypted' => encrypt_iban('TR32 0010 0099 9990 1234 5678 90', $key), 'status' => 'ACTIVE'],
    4 => ['legal_name' => 'Taslak', 'iban_encrypted' => encrypt_iban($iban2, $key), 'status' => 'DRAFT'],
];
$items = [
    ['tx_id' => 10, 'master_id' => 2, 'gross_kurus' => 100000, 'pro_net_kurus' => 88000, 'platform_fee_kurus' => 12000],
    ['tx_id' => 11, 'master_id' => 3, 'gross_kurus' => 50000, 'pro_net_kurus' => 44000, 'platform_fee_kurus' => 6000],
    ['tx_id' => 12, 'master_id' => 2, 'gross_kurus' => 20001, 'pro_net_kurus' => 17601, 'platform_fee_kurus' => 2400],
];

foreach ($items as &$item) {
    $item['bank_net_kurus'] = $item['pro_net_kurus'];
}
unset($item);

// --- Amount / cell helpers ---
check('amount tr format', payout_amount_tr(105601) === '1056,01');
check('amount pads kurus', payout_amount_tr(7) === '0,07');
check('formula cell neutralised', payout_csv_cell('=1+1') === "'=1+1" && payout_csv_cell('-5') === "'-5");
check('plain cell kept', payout_csv_cell('Usta Bir') === 'Usta Bir');

// --- Rows: reject unapproved profiles before decrypting anything ---
$blocked = payout_bank_rows($items, $profiles, static fn () => throw new RuntimeException('unexpected decryption'), 'TEST');
check('no provider approval, no bank rows', $blocked['rows'] === [] && $blocked['missing'] === [2,3]);
foreach ([2,3] as $id) {
    $profiles[$id] = ['user_id' => $id, 'provider' => 'PAYTR', 'status' => 'ACTIVE', 'sub_merchant_key' => "merchant-$id",
        'transfer_method' => 'BANK_FILE', 'provider_acceptance_ref' => "synthetic-$id", 'provider_accepted_at' => '2020-01-01 12:00:00'] + $profiles[$id];
}
// --- Rows: one transfer per pro, summed ---
$file = payout_bank_rows($items, $profiles, $decrypt, 'PAY-20261201-ABC');
check('no missing profiles', $file['missing'] === []);
check('one row per pro', count($file['rows']) === 2);
check('pro 2 summed (88000 + 17601)', $file['rows'][0]['master_id'] === 2 && $file['rows'][0]['kurus'] === 105601);
check('iban decrypted', $file['rows'][0]['iban'] === $iban2);
check('iban normalised (no spaces)', $file['rows'][1]['iban'] === 'TR320010009999901234567890');
check('description carries batch code', $file['rows'][0]['description'] === 'Ustanomi hakedis PAY-20261201-ABC');
check('rows total equals batch net', array_sum(array_column($file['rows'], 'kurus')) === 88000 + 44000 + 17601);

$withDraft = payout_bank_rows([['tx_id' => 1, 'master_id' => 4, 'pro_net_kurus' => 1, 'gross_kurus' => 1, 'platform_fee_kurus' => 0]] + [1 => $items[0]], $profiles, $decrypt, 'X');
check('draft profile reported missing', $withDraft['missing'] === [4]);
$noProfile = payout_bank_rows([['tx_id' => 1, 'master_id' => 99, 'pro_net_kurus' => 1]], $profiles, $decrypt, 'X');
check('no profile reported missing', $noProfile['missing'] === [99]);
$noPro = payout_bank_rows([['tx_id' => 1, 'master_id' => null, 'pro_net_kurus' => 1]], $profiles, $decrypt, 'X');
check('job without pro reported missing as 0', $noPro['missing'] === [0]);

// --- CSV ---
$csv = payout_bank_csv($file['rows']);
check('csv starts with utf-8 bom', str_starts_with($csv, "\xEF\xBB\xBF"));
$lines = array_values(array_filter(explode("\n", trim(substr($csv, 3)))));
check('csv header', $lines[0] === "\"Alıcı Unvanı\";IBAN;Tutar;Açıklama");
check('csv row 1', $lines[1] === "\"Usta Bir\";$iban2;1056,01;\"Ustanomi hakedis PAY-20261201-ABC\"");
check('csv neutralises formula in name', str_starts_with($lines[2], "\"'=HYPERLINK(\"\"x\"\")\""));
check('csv has header + 2 rows', count($lines) === 3);

// --- Bank reference ---
check('reference ok', payout_valid_bank_reference('EFT-2026/12-0001'));
check('reference too short', !payout_valid_bank_reference('ab'));
check('reference rejects spaces/quotes', !payout_valid_bank_reference('a b c d') && !payout_valid_bank_reference("abcd'"));

// --- Removing failed items ---
$r = payout_remove_failed($items, [11]);
check('remove failed ok', $r['ok']);
check('failed item gone', array_column($r['items'], 'tx_id') === [10, 12]);
check('totals recomputed and conserved', $r['gross'] === 120001 && $r['net'] === 105601 && $r['fee'] === 14400 && $r['net'] + $r['fee'] === $r['gross']);
check('no failures keeps all', count(payout_remove_failed($items, [])['items']) === 3);
check('all failed leaves empty', payout_remove_failed($items, [10, 11, 12])['items'] === []);
check('unknown tx rejected', payout_remove_failed($items, [999]) === ['ok' => false, 'error' => 'TX_NOT_IN_BATCH']);
$broken = [['tx_id' => 1, 'gross_kurus' => 10, 'pro_net_kurus' => 9, 'platform_fee_kurus' => 0]];
check('conservation violation detected', payout_remove_failed($broken, [])['error'] === 'KURUS_CONSERVATION_VIOLATION');

// --- Per-pro net for notifications ---
check('net by pro sums and skips no-pro', payout_net_by_pro($items + [3 => ['tx_id' => 13, 'master_id' => null, 'pro_net_kurus' => 5]]) === [2 => 105601, 3 => 44000]);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
// K3: partial settlement must not pay the pro the full held amount.
$plain = payout_payable_split(100000, 1200, null, null);
check('no decision: held amount split 88/12', $plain === ['gross_kurus' => 100000, 'pro_net_kurus' => 88000, 'platform_fee_kurus' => 12000]);
$partial = payout_payable_split(100000, 1200, 52800, 7200); // 60% done: 60000 gross, 40000 refunded
check('partial settlement: only the decided share is payable', $partial['pro_net_kurus'] === 52800 && $partial['gross_kurus'] === 60000);
check('partial settlement: payable + refund = held', $partial['gross_kurus'] + 40000 === 100000);

exit($failures === 0 ? 0 : 1);
