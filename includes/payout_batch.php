<?php

declare(strict_types=1);

require_once __DIR__ . '/payout.php';

/**
 * Paying an APPROVED payout batch by bank file (api/admin/finance.php
 * payout_bank_file / payout_mark_paid). Pure functions, tested without a DB
 * in tests/php/payout_batch_test.php.
 *
 * Batch items are the admin_payable_rows() shape stored in items_json:
 * tx_id, request_code, master_id, master_name, gross_kurus, pro_net_kurus,
 * platform_fee_kurus.
 */

const PAYOUT_BANK_CSV_HEADER = ['Alıcı Unvanı', 'IBAN', 'Tutar', 'Açıklama'];

/** Turkish money format for bank sheets: 1234,56 (no thousands separator). */
/**
 * What a released job pays out. A dispute decision (escrow_dispute_decisions)
 * wins over the held amount: after a partial settlement the customer got
 * part of it back, so only the decided pro share + fee is payable. Without a
 * decision the held amount is split at $feeBps.
 * @return array{gross_kurus:int, pro_net_kurus:int, platform_fee_kurus:int}
 */
function payout_payable_split(int $heldKurus, int $feeBps, ?int $decisionProKurus, ?int $decisionFeeKurus): array
{
    if ($decisionProKurus !== null && $decisionFeeKurus !== null) {
        return [
            'gross_kurus'        => $decisionProKurus + $decisionFeeKurus,
            'pro_net_kurus'      => $decisionProKurus,
            'platform_fee_kurus' => $decisionFeeKurus,
        ];
    }
    $fee = intdiv($heldKurus * $feeBps + 5000, 10000);
    return ['gross_kurus' => $heldKurus, 'pro_net_kurus' => $heldKurus - $fee, 'platform_fee_kurus' => $fee];
}

function payout_amount_tr(int $kurus): string
{
    $kurus = max(0, $kurus);
    return intdiv($kurus, 100) . ',' . str_pad((string)($kurus % 100), 2, '0', STR_PAD_LEFT);
}

/** Neutralises spreadsheet formula injection, same rule as finance.php export. */
function payout_csv_cell(string $v): string
{
    return preg_match('/^[=+\-@]/', $v) ? "'" . $v : $v;
}

/**
 * One transfer per pro: sums pro_net_kurus over the batch items. $profiles
 * maps user_id => pro_payout_profiles row (legal_name, iban_encrypted,
 * status). $decrypt turns iban_encrypted into the plain IBAN.
 *
 * @return array{rows: list<array{master_id: int, name: string, iban: string, kurus: int, description: string}>, missing: list<int>}
 *   missing: pros with no ready payout profile (or no pro at all, as 0); when
 *   non-empty the file must not be produced.
 */
function payout_bank_rows(array $items, array $profiles, callable $decrypt, string $batchCode): array
{
    $perPro = [];
    foreach ($items as $it) {
        $pro = (int)($it['master_id'] ?? 0);
        $perPro[$pro] = ($perPro[$pro] ?? 0) + (int)($it['bank_net_kurus'] ?? 0);
    }
    ksort($perPro);
    $rows = [];
    $missing = [];
    foreach ($perPro as $pro => $kurus) {
        $p = $profiles[$pro] ?? null;
        if ($pro <= 0 || $kurus <= 0 || payout_live_binding($p) === null || (int)$p['user_id'] !== $pro || (string)($p['iban_encrypted'] ?? '') === '') {
            $missing[] = $pro;
            continue;
        }
        $rows[] = [
            'master_id'   => $pro,
            'name'        => (string)$p['legal_name'],
            'iban'        => normalize_iban((string)$decrypt((string)$p['iban_encrypted'])),
            'kurus'       => $kurus,
            'description' => 'Ustanomi hakedis ' . $batchCode,
        ];
    }
    return ['rows' => $rows, 'missing' => $missing];
}

/** CSV text (UTF-8 BOM, ';' separated) for payout_bank_rows()['rows']. */
function payout_bank_csv(array $rows): string
{
    $fh = fopen('php://temp', 'w+b');
    fwrite($fh, "\xEF\xBB\xBF");
    fputcsv($fh, PAYOUT_BANK_CSV_HEADER, ';');
    foreach ($rows as $r) {
        fputcsv($fh, [
            payout_csv_cell($r['name']),
            payout_csv_cell($r['iban']),
            payout_amount_tr($r['kurus']),
            payout_csv_cell($r['description']),
        ], ';');
    }
    rewind($fh);
    $csv = (string)stream_get_contents($fh);
    fclose($fh);
    return $csv;
}

/** Bank reference the admin types when marking paid (dekont / EFT no). */
function payout_valid_bank_reference(string $ref): bool
{
    return (bool)preg_match('/^[A-Za-z0-9._\/-]{4,64}$/', $ref);
}

/**
 * Takes the items the bank returned out of a batch and recomputes the
 * totals. Every id in $failedTxIds must belong to the batch.
 *
 * @return array{ok: bool, error?: string, items?: list<array>, gross?: int, net?: int, fee?: int}
 */
function payout_remove_failed(array $items, array $failedTxIds): array
{
    $failed = array_values(array_unique(array_map('intval', $failedTxIds)));
    $inBatch = array_map(static fn(array $it): int => (int)$it['tx_id'], $items);
    foreach ($failed as $id) {
        if (!in_array($id, $inBatch, true)) {
            return ['ok' => false, 'error' => 'TX_NOT_IN_BATCH'];
        }
    }
    $kept = array_values(array_filter($items, static fn(array $it): bool => !in_array((int)$it['tx_id'], $failed, true)));
    $gross = array_sum(array_map(static fn(array $it): int => (int)$it['gross_kurus'], $kept));
    $net = array_sum(array_map(static fn(array $it): int => (int)$it['pro_net_kurus'], $kept));
    $fee = array_sum(array_map(static fn(array $it): int => (int)$it['platform_fee_kurus'], $kept));
    if ($net + $fee !== $gross) {
        return ['ok' => false, 'error' => 'KURUS_CONSERVATION_VIOLATION'];
    }
    return ['ok' => true, 'items' => $kept, 'gross' => $gross, 'net' => $net, 'fee' => $fee];
}

/**
 * Net kurus per pro over batch items (pros without an id skipped), for the
 * PAYOUT_SENT notification after a batch is marked paid.
 *
 * @return array<int, int>
 */
function payout_net_by_pro(array $items): array
{
    $out = [];
    foreach ($items as $it) {
        $pro = (int)($it['master_id'] ?? 0);
        if ($pro > 0) {
            $out[$pro] = ($out[$pro] ?? 0) + (int)($it['bank_net_kurus'] ?? 0);
        }
    }
    ksort($out);
    return $out;
}
