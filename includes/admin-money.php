<?php
declare(strict_types=1);

/**
 * Executing a four-eyes money approval (admin_dual_approvals):
 * ESCROW_RELEASE, ESCROW_REFUND and DISPUTE_DECISION share one path.
 *
 *  1. (tx) lock the approval + job, check four-eyes / not-a-party / state /
 *     kuruş conservation. If the customer gets money back and no refund was
 *     made yet, park the approval as EXECUTING and commit.
 *  2. (no tx) ask the provider for the refund. Failure: back to PENDING
 *     (audited); nothing else changed. Success: store refund_reference.
 *  3. (tx) apply: job status, escrow_transactions, the dispute decision row
 *     and dispute case, approval EXECUTED, audit.
 * An approval left EXECUTING with a refund_reference (step 3 failed) is
 * finished by running execute again: the provider is not called twice.
 */

require_once __DIR__ . '/admin-security.php';
require_once __DIR__ . '/escrow-jobs.php';
require_once __DIR__ . '/payments/gateway_factory.php';
require_once __DIR__ . '/notifications.php';

final class AdminMoneyError extends RuntimeException
{
    public function __construct(public readonly string $errorCode, public readonly int $status)
    {
        parent::__construct($errorCode);
    }
}

/** True when job $requestId already has a PENDING/EXECUTING approval (call under the job's row lock). */
function admin_job_has_open_approval(PDO $pdo, int $requestId): bool
{
    $q = $pdo->prepare("SELECT 1 FROM admin_dual_approvals WHERE service_request_id = :r AND status IN ('PENDING', 'EXECUTING') LIMIT 1");
    $q->execute([':r' => $requestId]);
    return (bool)$q->fetchColumn();
}

/** Target job status of an approval. */
function admin_approval_target(array $ap): string
{
    return match ((string)$ap['action_type']) {
        'ESCROW_RELEASE'   => 'CUSTOMER_APPROVED_RELEASED',
        'ESCROW_REFUND'    => 'REFUNDED',
        'DISPUTE_DECISION' => $ap['dispute_final_decision'] === 'FULL_REFUND_TO_CUSTOMER' ? 'REFUNDED' : 'CUSTOMER_APPROVED_RELEASED',
        default            => throw new AdminMoneyError('UNKNOWN_ACTION_TYPE', 422),
    };
}

/**
 * Who may execute: never the requester; the job must still be where the
 * request expects it. Pure, for tests.
 * @return string|null error code or null when fine
 */
function admin_approval_check(array $ap, array $req, int $adminId): ?string
{
    if ((int)$ap['requested_by_admin_id'] === $adminId) {
        return 'FOUR_EYES_REQUIRED';
    }
    if ((int)$ap['pro_net_kurus'] + (int)$ap['platform_fee_kurus'] + (int)$ap['customer_refund_kurus'] !== (int)$ap['amount_kurus']) {
        return 'KURUS_CONSERVATION_VIOLATION';
    }
    if (isset($req['agreed_amount_cents']) && (int)$req['agreed_amount_cents'] !== (int)$ap['amount_kurus']) {
        return 'AMOUNT_CHANGED';
    }
    if ($ap['action_type'] === 'DISPUTE_DECISION' && $req['escrow_status'] !== 'DISPUTED') {
        return 'DISPUTE_NOT_OPEN';
    }
    if ($ap['action_type'] !== 'DISPUTE_DECISION' && $req['escrow_status'] === 'DISPUTED') {
        return 'USE_DISPUTE_CENTER';
    }
    if (!can_transition_escrow((string)$req['escrow_status'], admin_approval_target($ap))) {
        return 'INVALID_ESCROW_TRANSITION';
    }
    return null;
}

/** @return array{approval:array<string,mixed>, req:array<string,mixed>} */
function admin_lock_approval(PDO $pdo, int $approvalId): array
{
    $lock = $pdo->prepare('SELECT * FROM admin_dual_approvals WHERE id = :id FOR UPDATE');
    $lock->execute([':id' => $approvalId]);
    $ap = $lock->fetch();
    if (!$ap) {
        throw new AdminMoneyError('APPROVAL_NOT_FOUND', 404);
    }
    $r = $pdo->prepare('SELECT id, customer_id, master_id, title, agreed_amount_cents, escrow_status, created_at FROM service_requests WHERE id = :id FOR UPDATE');
    $r->execute([':id' => (int)$ap['service_request_id']]);
    $req = $r->fetch();
    if (!$req) {
        throw new AdminMoneyError('REQUEST_NOT_FOUND', 404);
    }
    return ['approval' => $ap, 'req' => $req];
}

/**
 * Executes approval $approvalId as $admin. Returns the job's new status.
 * @param array<string,mixed> $admin
 */
function admin_execute_approval(PDO $pdo, array $admin, int $approvalId, string $idem, string $reason): string
{
    // Step 1
    $providerRef = '';
    $needsRefund = false;
    $pdo->beginTransaction();
    try {
        ['approval' => $ap, 'req' => $req] = admin_lock_approval($pdo, $approvalId);
        $finishing = $ap['status'] === 'EXECUTING' && $ap['refund_reference'] !== null;
        if ($ap['status'] !== 'PENDING' && !$finishing) {
            throw new AdminMoneyError('APPROVAL_NOT_PENDING', 409);
        }
        admin_assert_not_party($admin, [(int)$req['customer_id'], $req['master_id'] !== null ? (int)$req['master_id'] : null]);
        $err = admin_approval_check($ap, $req, (int)$admin['id']);
        if ($err !== null) {
            throw new AdminMoneyError($err, $err === 'FOUR_EYES_REQUIRED' ? 403 : 409);
        }
        $needsRefund = (int)$ap['customer_refund_kurus'] > 0 && $ap['refund_reference'] === null;
        if ($needsRefund) {
            $held = $pdo->prepare("SELECT provider_reference FROM escrow_transactions WHERE service_request_id = :id AND status = 'HELD' LIMIT 1");
            $held->execute([':id' => (int)$req['id']]);
            $providerRef = (string)($held->fetchColumn() ?: '');
            if ($providerRef === '') {
                throw new AdminMoneyError('REFUND_REFERENCE_MISSING', 409);
            }
            $pdo->prepare("UPDATE admin_dual_approvals SET status = 'EXECUTING' WHERE id = :id")->execute([':id' => $approvalId]);
            $pdo->commit();
        }
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }

    // Step 2: the provider, outside any transaction.
    if ($needsRefund) {
        try {
            $gateway = payment_gateway_from_env();
            $refund = $gateway->refund($providerRef, (int)$ap['customer_refund_kurus']);
        } catch (Throwable $e) {
            $refund = null;
        }
        if ($refund === null || !$refund->ok) {
            $pdo->beginTransaction();
            $pdo->prepare("UPDATE admin_dual_approvals SET status = 'PENDING' WHERE id = :id AND status = 'EXECUTING' AND refund_reference IS NULL")
                ->execute([':id' => $approvalId]);
            admin_audit($admin, 'REFUND_FAILED', 'ESCROW', (string)$req['id'], null,
                ['approval_id' => $approvalId, 'error' => $refund?->error ?? 'GATEWAY_UNAVAILABLE'], $reason);
            $pdo->commit();
            throw new AdminMoneyError($refund === null ? 'PAYMENT_GATEWAY_UNAVAILABLE' : 'PROVIDER_REFUND_FAILED', 502);
        }
        $pdo->prepare('UPDATE admin_dual_approvals SET refund_reference = :ref WHERE id = :id')
            ->execute([':ref' => $refund->refundReference, ':id' => $approvalId]);
        $pdo->beginTransaction();
        ['approval' => $ap, 'req' => $req] = admin_lock_approval($pdo, $approvalId);
    } elseif (!$pdo->inTransaction()) {
        $pdo->beginTransaction();
        ['approval' => $ap, 'req' => $req] = admin_lock_approval($pdo, $approvalId);
    }

    // Step 3
    try {
        $target = admin_approval_target($ap);
        $pdo->prepare('UPDATE service_requests SET escrow_status = :s,
                released_milestones = IF(:s2 = \'CUSTOMER_APPROVED_RELEASED\', 3, released_milestones) WHERE id = :id')
            ->execute([':s' => $target, ':s2' => $target, ':id' => (int)$req['id']]);
        $pdo->prepare("UPDATE escrow_transactions SET status = :ts, refund_reference = :ref WHERE service_request_id = :id AND status = 'HELD'")
            ->execute([
                ':ts'  => $target === 'REFUNDED' ? 'REFUNDED_TO_CUSTOMER' : 'RELEASED_TO_MASTER',
                ':ref' => $ap['refund_reference'],
                ':id'  => (int)$req['id'],
            ]);
        if ($ap['action_type'] === 'DISPUTE_DECISION') {
            $pdo->prepare(
                'INSERT INTO escrow_dispute_decisions (idempotency_key, service_request_id, total_kurus, suggested_decision, final_decision,
                    customer_refund_kurus, pro_payout_kurus, platform_fee_kurus, evidence_json, reason, decided_by_admin_id)
                 VALUES (:k, :r, :t, :sug, :fin, :ref, :pro, :fee, :ev, :reason, :a)'
            )->execute([
                ':k' => (string)$ap['idempotency_key'], ':r' => (int)$req['id'], ':t' => (int)$ap['amount_kurus'],
                ':sug' => (string)($ap['suggested_decision'] ?? ''), ':fin' => (string)$ap['dispute_final_decision'],
                ':ref' => (int)$ap['customer_refund_kurus'], ':pro' => (int)$ap['pro_net_kurus'], ':fee' => (int)$ap['platform_fee_kurus'],
                ':ev' => json_encode(['approval_id' => $approvalId]), ':reason' => (string)$ap['reason'], ':a' => (int)$admin['id'],
            ]);
            $pdo->prepare('UPDATE dispute_cases SET status = :st, resolved_at = NOW(), decision_note = :note WHERE service_request_id = :id')
                ->execute([':st' => dispute_status_for_decision((string)$ap['dispute_final_decision']), ':note' => mb_substr((string)$ap['reason'], 0, 500), ':id' => (int)$req['id']]);
        }
        $pdo->prepare("UPDATE admin_dual_approvals SET status = 'EXECUTED', decided_by_admin_id = :a, decided_at = NOW() WHERE id = :id")
            ->execute([':a' => (int)$admin['id'], ':id' => $approvalId]);
        admin_audit($admin, $ap['action_type'] . '_EXECUTED', 'ESCROW', (string)$req['id'], ['escrow_status' => $req['escrow_status']],
            ['escrow_status' => $target, 'approval_id' => $approvalId, 'idempotency_key' => $idem,
             'customer_refund_kurus' => (int)$ap['customer_refund_kurus'], 'pro_net_kurus' => (int)$ap['pro_net_kurus']], $reason);
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    return $target;
}

/**
 * Tells the customer and the pro how their dispute ended (JOB_RESOLVED).
 * Every endpoint that can execute a DISPUTE_DECISION approval calls this
 * after admin_execute_approval(); for any other approval, or one that is not
 * EXECUTED, it sends nothing and returns false.
 */
function admin_notify_dispute_resolved(PDO $pdo, int $approvalId): bool
{
    $d = $pdo->prepare(
        "SELECT r.customer_id, r.master_id, r.title, d.final_decision, d.customer_refund_kurus, d.pro_payout_kurus, d.service_request_id
         FROM admin_dual_approvals a
         JOIN escrow_dispute_decisions d ON d.service_request_id = a.service_request_id
         JOIN service_requests r ON r.id = a.service_request_id
         WHERE a.id = :ap AND a.action_type = 'DISPUTE_DECISION' AND a.status = 'EXECUTED'"
    );
    $d->execute([':ap' => $approvalId]);
    $row = $d->fetch();
    if (!$row) {
        return false;
    }
    notify_marketplace($pdo, [(int)$row['customer_id'], $row['master_id'] !== null ? (int)$row['master_id'] : null], 0, 'JOB_RESOLVED', [
        'jobTitle'    => (string)$row['title'],
        'jobCode'     => (string)$row['service_request_id'],
        'decision'    => (string)$row['final_decision'],
        'refundKurus' => (int)$row['customer_refund_kurus'],
        'payoutKurus' => (int)$row['pro_payout_kurus'],
    ]);
    return true;
}
