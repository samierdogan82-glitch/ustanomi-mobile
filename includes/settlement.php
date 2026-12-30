<?php
declare(strict_types=1);

require_once __DIR__ . '/payout_batch.php';

const SETTLEMENT_RULE = 'TR-9284-2026-12-v1';

function settlement_kurus(mixed $value): int
{
    if (!is_int($value) || $value < 0 || $value > 9999999999999) {
        throw new DomainException('INVALID_KURUS');
    }
    return $value;
}

function settlement_ref(mixed $value): string
{
    if (!is_string($value) || !preg_match('/\A[A-Za-z0-9][A-Za-z0-9._\/-]{2,95}\z/', $value)) {
        throw new DomainException('INVALID_DOCUMENT_REFERENCE');
    }
    return $value;
}

/** VAT is the amount on the corrected service document. Only the fee charged
 * to the pro belongs here. Card installment surcharges never enter this sum. */
function settlement_calculate(int $order, int $refund, int $commission, array $data): array
{
    settlement_kurus($order);
    settlement_kurus($refund);
    settlement_kurus($commission);
    $gross = $order - $refund;
    $vat = settlement_kurus($data['vat_kurus'] ?? null);
    $cost = settlement_kurus($data['provider_fee_kurus'] ?? null);
    if ($gross <= 0 || $vat >= $gross || $commission >= $gross) {
        throw new DomainException('INVALID_SETTLEMENT_BASE');
    }
    $tax = $data['tax_status'] ?? null;
    $rate = match ($tax) {
        'WITHHOLD' => 100,
        'EXEMPT' => 0,
        default => throw new DomainException('TAX_STATUS_REQUIRED'),
    };
    $reason = is_string($data['exemption_reason'] ?? null) ? trim($data['exemption_reason']) : '';
    if ($tax === 'EXEMPT' && (mb_strlen($reason) < 10 || mb_strlen($reason) > 255)) {
        throw new DomainException('EXEMPTION_REASON_REQUIRED');
    }
    $base = $gross - $vat;
    $withheld = intdiv($base * $rate + 5000, 10000);
    $bank = $gross - $commission - $cost - $withheld;
    if ($bank <= 0) {
        throw new DomainException('NONPOSITIVE_BANK_NET');
    }
    // Provisional pilot envelope, not tax advice. C01 must confirm before payout.
    // Only the VAT-inclusive 20% pattern in the approved test vectors, nearest kuruş.
    if ($vat !== intdiv($gross + 3, 6)) {
        throw new DomainException('VAT_RATE_REVIEW_REQUIRED');
    }
    if ($cost > intdiv($gross * 140, 10000)) {
        throw new DomainException('PROVIDER_FEE_LIMIT');
    }
    return [
        'tax_status' => $tax, 'tax_evidence' => settlement_ref($data['tax_evidence'] ?? null),
        'accountant_ref' => settlement_ref($data['accountant_ref'] ?? null),
        'exemption_reason' => $rate === 0 ? $reason : null,
        'service_invoice' => settlement_ref($data['service_invoice'] ?? null),
        'commission_invoice' => settlement_ref($data['commission_invoice'] ?? null),
        'provider_statement' => settlement_ref($data['provider_statement'] ?? null),
        'refund_kurus' => $refund, 'gross_kurus' => $gross, 'vat_kurus' => $vat, 'base_kurus' => $base,
        'platform_fee_kurus' => $commission, 'provider_fee_kurus' => $cost,
        'rate_bps' => $rate, 'withheld_kurus' => $withheld, 'bank_net_kurus' => $bank,
        'rule_version' => SETTLEMENT_RULE,
    ];
}

/** One transfer per pro. A rejected transfer must return every item for that pro. */
function settlement_bank_result(array $items, array $failedIds, mixed $reported): array
{
    $kept = payout_remove_failed($items, $failedIds);
    if (!$kept['ok']) {
        throw new DomainException($kept['error']);
    }
    $groups = [];
    foreach ($items as $item) {
        $master = (int)$item['master_id'];
        $failed = in_array((int)$item['tx_id'], $failedIds, true);
        if (isset($groups[$master]) && $groups[$master] !== $failed) {
            throw new DomainException('PARTIAL_BANK_TRANSFER_RESULT');
        }
        $groups[$master] = $failed;
        if (!$failed && (!isset($item['bank_net_kurus']) || (int)$item['bank_net_kurus'] <= 0
            || (int)$item['bank_net_kurus'] + (int)$item['withheld_kurus'] + (int)$item['provider_fee_kurus'] !== (int)$item['pro_net_kurus'])) {
            throw new DomainException('SETTLEMENT_REQUIRED');
        }
    }
    $actual = settlement_kurus($reported);
    if ($actual !== array_sum(array_column($kept['items'], 'bank_net_kurus'))) {
        throw new DomainException('BANK_AMOUNT_MISMATCH');
    }
    return $kept + ['bank' => $actual];
}
