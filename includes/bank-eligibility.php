<?php
declare(strict_types=1);

require_once __DIR__ . '/payout.php';

/** Recheck the exact checkout acceptance before batch creation, approval or export.
 * @return array<int,array<string,mixed>>|null Bank profiles, or null to block the entire batch.
 */
function eligible_bank_profiles(PDO $pdo, array $items, ?int $batchId): ?array
{
    if (!payout_live_mode() || !$items) {
        return null;
    }
    if (!bank_matches_settlements($pdo, $items)) {
        return null;
    }
    return bank_profiles_matching_checkout($pdo, $items, $batchId);
}

/** Recheck frozen deductions before creating, approving or exporting a file. */
function bank_matches_settlements(PDO $pdo, array $items): bool
{
    if (!$items) {
        return false;
    }
    $ids = array_column($items, 'tx_id');
    $params = implode(',', array_fill(0,count($ids),'?'));
    $stmt = $pdo->prepare("SELECT s.* FROM payout_settlements s JOIN escrow_transactions t ON t.id=s.tx_id
        LEFT JOIN payment_chargebacks c ON c.tx_id=t.id
        WHERE s.voided_at IS NULL AND (c.status IS NULL OR c.status='REJECTED') AND s.tx_id IN ($params) AND s.gross_kurus+s.refund_kurus=t.amount_cents"
        . ($pdo->inTransaction() ? ' FOR UPDATE' : ''));
    $stmt->execute($ids);
    $rows = array_column($stmt->fetchAll(),null,'tx_id');
    if (count($rows) !== count($items)) {
        return false;
    }
    foreach ($items as $item) {
        $row = $rows[$item['tx_id']];
        foreach (['master_id','gross_kurus','platform_fee_kurus','withheld_kurus','provider_fee_kurus','bank_net_kurus'] as $field) {
            if (!isset($item[$field]) || (int)$item[$field] !== (int)$row[$field]) {
                return false;
            }
        }
    }
    return true;
}

/** Read-only match, also exercised with synthetic rows in the isolated database. */
function bank_profiles_matching_checkout(PDO $pdo, array $items, ?int $batchId): ?array
{
    if (!$items) {
        return null;
    }
    $ids = array_map(static fn (array $item): int => (int)$item['tx_id'], $items);
    $params = implode(',', array_fill(0, count($ids), '?'));
    $query = $pdo->prepare("SELECT t.id AS tx_id, r.payout_binding, p.user_id, p.legal_name, p.iban_encrypted,
        p.status, p.provider, p.sub_merchant_key, p.provider_acceptance_ref, p.provider_accepted_at, p.transfer_method
        FROM escrow_transactions t JOIN service_requests r ON r.id = t.service_request_id
        JOIN pro_payout_profiles p ON p.user_id = r.master_id
        WHERE t.id IN ($params) AND t.status = 'RELEASED_TO_MASTER' AND t.provider = 'PAYTR'
        AND t.webhook_verified = 1 AND t.payout_batch_id <=> ?" . ($pdo->inTransaction() ? ' FOR UPDATE' : ''));
    $query->execute([...$ids, $batchId]);
    $rows = array_column($query->fetchAll(), null, 'tx_id');
    if (count($rows) !== count($items)) {
        return null;
    }
    $profiles = [];
    foreach ($items as $item) {
        $row = $rows[(int)$item['tx_id']] ?? null;
        $binding = payout_live_binding($row);
        if ($binding === null || (int)$row['user_id'] !== (int)$item['master_id']
            || !hash_equals($binding, (string)$row['payout_binding'])) {
            return null;
        }
        $profiles[(int)$row['user_id']] = $row;
    }
    return $profiles;
}
