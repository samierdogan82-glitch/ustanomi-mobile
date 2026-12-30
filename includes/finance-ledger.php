<?php
declare(strict_types=1);

require_once __DIR__ . '/admin-security.php';

/** Original receipts before FP-ADMIN used the fixed 1200 bps split. */
function job_fee_bps(PDO $pdo, int $jobId, string $createdAt): int
{
    $q = $pdo->prepare('SELECT snapshot_json FROM checkout_agreements WHERE service_request_id=?');
    $q->execute([$jobId]);
    $json = $q->fetchColumn();
    if ($json === false) {
        return admin_escrow_fee_bps_at($createdAt);
    }
    $price = json_decode($json, true, 512, JSON_THROW_ON_ERROR)['price'];
    return (int)($price['platformFeeBps'] ?? ADMIN_DEFAULT_ESCROW_FEE_BPS);
}

function job_ledger_split(PDO $pdo, int $jobId, int $total, string $createdAt): array
{
    $q = $pdo->prepare('SELECT l.total_amount_kurus,l.platform_commission_kurus,l.sub_merchant_share_kurus
        FROM ledger_transactions l JOIN escrow_transactions t ON l.escrow_tx_id=t.id WHERE t.service_request_id=?');
    $q->execute([$jobId]);
    if (!($row = $q->fetch())) {
        return admin_split_kurus($total,job_fee_bps($pdo,$jobId,$createdAt));
    }
    $fee = (int)$row['platform_commission_kurus'];
    $net = (int)$row['sub_merchant_share_kurus'];
    if ((int)$row['total_amount_kurus'] !== $total || $fee+$net !== $total) {
        throw new DomainException('LEDGER_AMOUNT_CHANGED');
    }
    return ['net_kurus'=>$net,'fee_kurus'=>$fee,'total_kurus'=>$total];
}

function ledger_close_job(PDO $pdo, int $jobId): void
{
    $pdo->prepare("UPDATE ledger_transactions l JOIN escrow_transactions t ON t.id=l.escrow_tx_id
        SET l.escrow_status=IF(t.status='REFUNDED_TO_CUSTOMER','IADE_EDILDI','USTAYA_AKTARILDI')
        WHERE t.service_request_id=? AND t.status IN ('REFUNDED_TO_CUSTOMER','RELEASED_TO_MASTER')")->execute([$jobId]);
}
