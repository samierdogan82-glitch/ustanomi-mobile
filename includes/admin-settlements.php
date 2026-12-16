<?php
declare(strict_types=1);

require_once __DIR__ . '/admin-security.php';
require_once __DIR__ . '/settlement.php';

/** One job has exactly one escrow transaction. Never take a refund or commission from the browser. */
function finance_job(PDO $pdo, int $jobId, bool $lock = false): array
{
    $q = $pdo->prepare("SELECT r.id AS job_id,r.request_code,r.customer_id,r.master_id,r.created_at,
        t.id AS tx_id,t.provider,t.status,t.amount_cents,t.refund_reference,t.collected_kurus,t.installment_fee_kurus,
        t.payout_batch_id,b.status AS batch_status,b.bank_reference,b.batch_code,
        d.customer_refund_kurus,d.pro_payout_kurus,d.platform_fee_kurus AS decision_fee,
        l.platform_commission_kurus,l.sub_merchant_share_kurus
        FROM service_requests r JOIN escrow_transactions t ON t.service_request_id=r.id
        LEFT JOIN escrow_dispute_decisions d ON d.service_request_id=r.id
        LEFT JOIN ledger_transactions l ON l.transaction_id=t.provider_reference
        LEFT JOIN payout_batches b ON b.id=t.payout_batch_id
        WHERE r.id=?" . ($lock ? ' FOR UPDATE' : ''));
    $q->execute([$jobId]);
    $row = $q->fetch(PDO::FETCH_ASSOC);
    if (!$row) {
        throw new DomainException('PAYMENT_NOT_FOUND');
    }
    $order = (int)$row['amount_cents'];
    $refund = $row['status'] === 'REFUNDED_TO_CUSTOMER' ? $order : (int)$row['customer_refund_kurus'];
    $split = payout_payable_split($order, admin_escrow_fee_bps_at($row['created_at']),
        $row['pro_payout_kurus'] ?? $row['sub_merchant_share_kurus'],
        $row['decision_fee'] ?? $row['platform_commission_kurus']);
    if ($refund === $order) {
        $split = ['gross_kurus'=>0, 'platform_fee_kurus'=>0, 'pro_net_kurus'=>0];
    }
    if ($refund + $split['gross_kurus'] !== $order || ($refund > 0 && !$row['refund_reference'])) {
        throw new DomainException('REFUND_NOT_RECONCILED');
    }
    $s = $pdo->prepare('SELECT * FROM payout_settlements WHERE tx_id=?');
    $s->execute([$row['tx_id']]);
    $settlement = $s->fetch(PDO::FETCH_ASSOC) ?: null;
    $c = $pdo->prepare('SELECT * FROM payment_chargebacks WHERE tx_id=?');
    $c->execute([$row['tx_id']]);
    $case = $c->fetch(PDO::FETCH_ASSOC) ?: null;
    unset($settlement['idempotency_key'], $case['open_key'], $case['close_key']);
    return $row + $split + ['refund_kurus'=>$refund,'settlement'=>$settlement,'chargeback'=>$case];
}

function finance_record_settlement(PDO $pdo, array $job, array $data, int $actor, string $key): bool
{
    $values = settlement_calculate((int)$job['amount_cents'], $job['refund_kurus'], $job['platform_fee_kurus'], $data);
    if ($job['settlement'] !== null) {
        foreach ($values as $field=>$value) {
            if ((string)$job['settlement'][$field] !== (string)$value) {
                throw new DomainException('SETTLEMENT_ALREADY_RECORDED');
            }
        }
        return false;
    }
    if ($job['status'] !== 'RELEASED_TO_MASTER' || $job['payout_batch_id'] !== null || !$job['master_id']) {
        throw new DomainException('PAYMENT_NOT_RELEASED');
    }
    $values += ['tx_id'=>$job['tx_id'], 'master_id'=>$job['master_id'], 'recorded_by'=>$actor, 'idempotency_key'=>$key];
    // All column names come from settlement_calculate, never request keys.
    $columns = implode(',', array_keys($values));
    $slots = implode(',', array_fill(0, count($values), '?'));
    $pdo->prepare("INSERT INTO payout_settlements ($columns) VALUES ($slots)")->execute(array_values($values));
    return true;
}

/** A bank dispute records an external movement only. It cannot refund, release, or requeue any transfer. */
function finance_chargeback(PDO $pdo, array $job, array $data, int $actor, string $key, bool $close): bool
{
    $s = $job['settlement'];
    if (!$s || $job['batch_status'] !== 'PAID' || !$job['bank_reference'] || $job['status'] !== 'RELEASED_TO_MASTER'
        || (int)$s['refund_kurus'] !== $job['refund_kurus'] || (int)$s['master_id'] !== (int)$job['master_id']) {
        throw new DomainException('PAID_SETTLEMENT_REQUIRED');
    }
    $caseRef = settlement_ref($data['case_ref'] ?? null);
    $case = $job['chargeback'];
    $collected = (int)($job['collected_kurus'] ?? $job['amount_cents']);
    if (!$close) {
        $amount = settlement_kurus($data['claimed_kurus'] ?? null);
        if ($amount <= 0 || $amount > $collected) {
            throw new DomainException('INVALID_CLAIM');
        }
        if ($case !== null) {
            if ($case['case_ref'] !== $caseRef || (int)$case['claimed_kurus'] !== $amount) {
                throw new DomainException('CHARGEBACK_CONFLICT');
            }
            return false;
        }
        $pdo->prepare('INSERT INTO payment_chargebacks
            (tx_id,case_ref,claimed_kurus,owner_id,batch_id,bank_reference,bank_net_kurus,prior_refund_kurus,prior_refund_ref,open_key)
            VALUES (?,?,?,?,?,?,?,?,?,?)')->execute([$job['tx_id'],$caseRef,$amount,$actor,$job['payout_batch_id'],
                $job['bank_reference'],$s['bank_net_kurus'],$job['refund_kurus'],$job['refund_reference'],$key]);
        return true;
    }
    if (!$case || $case['case_ref'] !== $caseRef || (int)$case['owner_id'] !== $actor) {
        throw new DomainException('CASE_OWNER_REQUIRED');
    }
    $debit = settlement_kurus($data['debited_kurus'] ?? null);
    $ref = settlement_ref($data['result_ref'] ?? null);
    if ($case['status'] !== 'OPEN') {
        if ($ref !== $case['result_ref'] || $debit !== (int)$case['debited_kurus']) {
            throw new DomainException('CASE_ALREADY_CLOSED');
        }
        return false;
    }
    if ($case['bank_reference'] !== $job['bank_reference'] || (int)$case['batch_id'] !== (int)$job['payout_batch_id']
        || (int)$case['bank_net_kurus'] !== (int)$s['bank_net_kurus'] || (int)$case['prior_refund_kurus'] !== $job['refund_kurus']
        || $case['prior_refund_ref'] !== $job['refund_reference'] || $debit > (int)$case['claimed_kurus']
        || $debit + $job['refund_kurus'] > $collected) {
        throw new DomainException('CHARGEBACK_REVIEW_REQUIRED');
    }
    $pdo->prepare("UPDATE payment_chargebacks SET status=?,debited_kurus=?,result_ref=?,closed_at=UTC_TIMESTAMP(),close_key=?
        WHERE tx_id=? AND status='OPEN'")->execute([$debit ? 'DEBITED' : 'REJECTED',$debit,$ref,$key,$job['tx_id']]);
    return true;
}

function finance_record_action(PDO $pdo, array $admin, string $action, array $payload, string $key, string $reason): array
{
    $pdo->beginTransaction();
    try {
        $job = finance_job($pdo, (int)($payload['job_id'] ?? 0), true);
        admin_assert_not_party($admin, [(int)$job['customer_id'], (int)$job['master_id']]);
        $changed = $action === 'record_settlement'
            ? finance_record_settlement($pdo,$job,$payload,(int)$admin['id'],$key)
            : finance_chargeback($pdo,$job,$payload,(int)$admin['id'],$key,$action === 'close_chargeback');
        if ($changed) {
            admin_audit($admin,strtoupper($action),'ESCROW_TX',(string)$job['tx_id'],null,
                ['job_id'=>$job['job_id'],'idempotency_key'=>$key],$reason);
        }
        $pdo->commit();
        return ['success'=>true, 'idempotent_replay'=>!$changed];
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        if ($e instanceof PDOException && $e->getCode() === '23000') {
            throw new DomainException('FINANCE_REFERENCE_CONFLICT');
        }
        throw $e;
    }
}
