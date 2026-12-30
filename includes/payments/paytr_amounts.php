<?php
declare(strict_types=1);

/** Status query uses decimal TL, callback uses integer kuruş. Never round floats. */
function paytr_decimal_kurus(mixed $value): ?int
{
    if ((!is_string($value) && !is_int($value)) ||
        !preg_match('/\A([0-9]{1,14})(?:[.,]([0-9]{1,2}))?\z/', (string)$value, $parts)) {
        return null;
    }
    return (int)$parts[1] * 100 + (int)str_pad($parts[2] ?? '', 2, '0');
}

/** Never use the unsigned installment fields in the callback itself. */
function paytr_verified_installments(array $reply, string $oid, int $price, int $paid, bool $testMode): ?int
{
    $count = $reply['taksit'] ?? null;
    if ($price <= 0 || $paid <= $price || ($reply['status'] ?? '') !== 'success'
        || ($reply['merchant_oid'] ?? $oid) !== $oid
        || !in_array($reply['currency'] ?? null, ['TL','TRY'], true)
        || !in_array($reply['test_mode'] ?? null, $testMode ? ['1',1] : ['0',0], true)
        || !empty($reply['returns'])
        || paytr_decimal_kurus($reply['payment_amount'] ?? null) !== $price
        || paytr_decimal_kurus($reply['payment_total'] ?? null) !== $paid
        || (!is_string($count) && !is_int($count)) || !preg_match('/\A(?:[2-9]|1[0-2])\z/', (string)$count)) {
        return null;
    }
    return (int)$count;
}

/** Store the signed collection and its origin in the same transaction as the decision. */
function paytr_record_amount(PDO $pdo, array $tx, int $paid, ?int $count, string $decision): void
{
    $difference = $paid - (int)$tx['amount_cents'];
    $source = match (true) {
        $decision === 'LATE_SUCCESS' => 'LATE_CALLBACK',
        $decision === 'PRICE_CONFLICT' => 'JOB_PRICE_CONFLICT',
        $difference < 0 => 'UNDERPAID',
        $difference === 0 => 'SIGNED_CALLBACK',
        $count !== null => 'PAYTR_STATUS_INSTALLMENT',
        default => 'UNEXPLAINED_EXCESS',
    };
    $review = in_array($decision, ['AMOUNT_MISMATCH', 'PRICE_CONFLICT'], true);
    $pdo->prepare('UPDATE escrow_transactions SET payment_url=NULL, collected_kurus=?, installment_fee_kurus=?,
        installment_count=?, amount_source=?, amount_checked_at=UTC_TIMESTAMP(),
        status=?, webhook_verified=1 WHERE id=?')->execute([
            $paid, $decision === 'HOLD' ? $difference : null, $decision === 'HOLD' ? $count : null,
            $source, $review ? 'AMOUNT_REVIEW' : $tx['status'], $tx['id'],
        ]);
}

/** Filter by the Istanbul business day of the callback, independent of checkout time. */
function paytr_daily_amounts(PDO $pdo, string $day): array
{
    $date = DateTimeImmutable::createFromFormat('!Y-m-d', $day, new DateTimeZone('Europe/Istanbul'));
    if (!$date || $date->format('Y-m-d') !== $day) {
        throw new InvalidArgumentException('INVALID_REPORT_DAY');
    }
    $utc = new DateTimeZone('UTC');
    $stmt = $pdo->prepare("SELECT t.service_request_id AS job_id, t.provider_reference, t.amount_checked_at AS checked_utc,
        t.amount_cents AS order_kurus, t.collected_kurus, t.installment_fee_kurus, t.installment_count,
        t.amount_source, t.status, l.platform_commission_kurus, l.sub_merchant_share_kurus
        FROM escrow_transactions t LEFT JOIN ledger_transactions l ON l.transaction_id=t.provider_reference
        WHERE t.provider='PAYTR' AND t.amount_checked_at >= ? AND t.amount_checked_at < ?
        ORDER BY t.amount_checked_at,t.id");
    $stmt->execute([$date->setTimezone($utc)->format('Y-m-d H:i:s'),
        $date->modify('+1 day')->setTimezone($utc)->format('Y-m-d H:i:s')]);
    return $stmt->fetchAll(PDO::FETCH_ASSOC);
}
