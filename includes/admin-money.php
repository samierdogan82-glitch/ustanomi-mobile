<?php
declare(strict_types=1);

// A refund remains EXECUTING until its reference is durable and the locked
// settlement succeeds. A different administrator can reconcile it after a crash.
require_once __DIR__ . '/payments/paytr_callback.php';
require_once __DIR__ . '/admin-security.php';
require_once __DIR__ . '/escrow-jobs.php';
require_once __DIR__ . '/payments/gateway_factory.php';
require_once __DIR__ . '/paid-visits.php';
require_once __DIR__ . '/finance-ledger.php';

final class AdminMoneyError extends RuntimeException
{
    public function __construct(public readonly string $errorCode, public readonly int $status)
    {
        parent::__construct($errorCode);
    }
}


/** Target job status of an approval. */
function admin_approval_target(array $ap): string
{
    return match ((string)$ap['action_type']) {
        'ESCROW_RELEASE'   => 'CUSTOMER_APPROVED_RELEASED',
        'AMOUNT_ACCEPT'    => 'FUNDS_HELD_IN_POOL',
        'ESCROW_REFUND', 'AMOUNT_REFUND' => 'REFUNDED',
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
    if (in_array($ap['action_type'], ['AMOUNT_ACCEPT', 'AMOUNT_REFUND'], true)) {
        if ($req['escrow_status'] !== 'PENDING_PAYMENT'
            || (int)$req['agreed_amount_cents'] !== (int)$ap['review_quote_kurus']) {
            return 'REVIEW_CHANGED';
        }
        $expected = $ap['action_type'] === 'AMOUNT_REFUND' ? (int)$ap['amount_kurus'] : 0;
        return $expected === (int)$ap['customer_refund_kurus'] ? null : 'INVALID_REVIEW_AMOUNT';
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
    $r = $pdo->prepare('SELECT id, request_code, customer_id, master_id, title, agreed_amount_cents, escrow_status, created_at FROM service_requests WHERE id = :id FOR UPDATE');
    $r->execute([':id' => (int)$ap['service_request_id']]);
    $req = $r->fetch();
    if (!$req) {
        throw new AdminMoneyError('REQUEST_NOT_FOUND', 404);
    }
    return ['approval' => $ap, 'req' => $req];
}

function admin_money_snapshot(PDO $pdo, array $admin, int $approvalId): array
{
    ['approval' => $ap, 'req' => $req] = admin_lock_approval($pdo, $approvalId);
    if (!in_array($ap['status'], ['PENDING', 'EXECUTING'], true)) {
        throw new AdminMoneyError('APPROVAL_NOT_PENDING', 409);
    }
    admin_assert_not_party($admin, [(int)$req['customer_id'], (int)$req['master_id']]);
    $err = admin_approval_check($ap, $req, (int)$admin['id']);
    if ($err !== null) {
        throw new AdminMoneyError($err, $err === 'FOUR_EYES_REQUIRED' ? 403 : 409);
    }
    $q = $pdo->prepare('SELECT id, provider, provider_reference, amount_cents, collected_kurus, status,
        webhook_verified, checkout_key, refund_reference FROM escrow_transactions WHERE service_request_id=? FOR UPDATE');
    $q->execute([$req['id']]);
    $tx = $q->fetch(PDO::FETCH_ASSOC);
    $review = in_array($ap['action_type'], ['AMOUNT_ACCEPT','AMOUNT_REFUND'], true);
    if (!$tx || $tx['status'] !== ($review ? 'AMOUNT_REVIEW' : 'HELD') || $tx['refund_reference'] !== null
        || ($review && ($tx['provider'] !== 'PAYTR' || !$tx['webhook_verified']))
        || (int)($review ? $tx['collected_kurus'] : $tx['amount_cents']) !== (int)$ap['amount_kurus']
        || (int)$ap['amount_kurus'] <= 0
        || (int)$ap['customer_refund_kurus'] > (int)($tx['collected_kurus'] ?? $tx['amount_cents'])) {
        throw new AdminMoneyError('ESCROW_AMOUNT_OR_STATE_CHANGED', 409);
    }
    if ($ap['action_type'] === 'ESCROW_RELEASE') {
        $expected = job_ledger_split($pdo,(int)$req['id'],(int)$ap['amount_kurus'],$req['created_at']);
        if ((int)$ap['platform_fee_kurus'] !== $expected['fee_kurus'] || (int)$ap['pro_net_kurus'] !== $expected['net_kurus']) {
            throw new AdminMoneyError('LEDGER_SPLIT_CHANGED',409);
        }
    }
    return [$ap, $req, $tx];
}

/** MySQL connection lock serializes retries across commits, without holding job rows over HTTP. */
function admin_execute_approval(PDO $pdo, array $admin, int $approvalId, string $idem, string $reason,
    ?PaymentGateway $gateway = null): string
{
    $name = 'ustanomi:refund:' . $approvalId;
    $lock = $pdo->prepare('SELECT GET_LOCK(?, 0)');
    $lock->execute([$name]);
    if ((int)$lock->fetchColumn() !== 1) {
        throw new AdminMoneyError('APPROVAL_BUSY', 409);
    }
    try {
        return admin_apply_approval($pdo, $admin, $approvalId, $idem, $reason, $gateway);
    } finally {
        $pdo->prepare('SELECT RELEASE_LOCK(?)')->execute([$name]);
    }
}

function admin_apply_approval(PDO $pdo, array $admin, int $approvalId, string $idem, string $reason,
    ?PaymentGateway $gateway): string
{
    $pdo->beginTransaction();
    try {
        [$ap, $req, $tx] = admin_money_snapshot($pdo, $admin, $approvalId);
        $recover = $ap['status'] === 'EXECUTING';
        $needsRefund = (int)$ap['customer_refund_kurus'] > 0 && $ap['refund_reference'] === null;
        if ($recover && (int)$ap['customer_refund_kurus'] === 0) {
            throw new AdminMoneyError('INVALID_RECOVERY', 409);
        }
        if ($needsRefund) {
            $providerRef = (string)$tx['provider_reference'];
            $gateway ??= payment_gateway_from_env();
            if ($providerRef === '' || payment_provider_code($gateway) !== $tx['provider']) {
                throw new AdminMoneyError('REFUND_PROVIDER_MISMATCH', 409);
            }
            $reference = $ap['refund_request_ref'] ?? 'USTREF' . $approvalId;
            $legacy = $recover && $ap['refund_request_ref'] === null;
            $storedRequest = $legacy ? null : $reference;
            if (!$recover) {
                $pdo->prepare("UPDATE admin_dual_approvals SET status = 'EXECUTING', refund_request_ref=? WHERE id=?")
                    ->execute([$reference, $approvalId]);
            }
            admin_audit($admin, $recover ? 'REFUND_RECOVERY' : 'REFUND_STARTED', 'ESCROW', (string)$req['id'], null,
                ['approval_id'=>$approvalId, 'reference'=>$reference, 'requester'=>$ap['requested_by_admin_id']], $reason);
            $pdo->commit();
            $kurus = (int)$ap['customer_refund_kurus'];
            try {
                $confirmed = null;
                if ($recover) {
                    if (!$gateway instanceof PaytrGateway) {
                        throw new RuntimeException('STATUS_UNAVAILABLE');
                    }
                    $confirmed = $gateway->refundStatus($providerRef, $kurus, $reference,
                        (int)($tx['collected_kurus'] ?? $tx['amount_cents']), $legacy);
                }
                if ($confirmed === null) {
                    if ($legacy) {
                        // Preserve legacy matching across failed status queries until we actually retry.
                        $claim = $pdo->prepare("UPDATE admin_dual_approvals SET refund_request_ref=?
                            WHERE id=? AND status='EXECUTING' AND refund_request_ref IS NULL AND refund_reference IS NULL");
                        $claim->execute([$reference, $approvalId]);
                        if ($claim->rowCount() !== 1) {
                            throw new RuntimeException('RECOVERY_CHANGED');
                        }
                        $storedRequest = $reference;
                    }
                    $refund = $gateway instanceof PaytrGateway
                        ? $gateway->refund($providerRef, $kurus, $reference)
                        : $gateway->refund($providerRef, (int)$ap['customer_refund_kurus']);
                    if (!$refund->ok || !$refund->refundReference) {
                        throw new RuntimeException('UNCONFIRMED');
                    }
                    $confirmed = $refund->refundReference;
                }
            } catch (Throwable) {
                admin_audit($admin, 'REFUND_UNCERTAIN', 'ESCROW', (string)$req['id'], null,
                    ['approval_id'=>$approvalId, 'reference'=>$reference], $reason);
                throw new AdminMoneyError('REFUND_UNCERTAIN', 502);
            }
            // Autocommit before the final transaction. A crash here is recoverable either way.
            $store = $pdo->prepare("UPDATE admin_dual_approvals SET refund_reference = :ref
                WHERE id=:id AND status='EXECUTING' AND refund_reference IS NULL AND refund_request_ref <=> :request");
            $store->execute([':ref'=>$confirmed, ':id'=>$approvalId, ':request'=>$storedRequest]);
            if ($store->rowCount() !== 1) {
                throw new AdminMoneyError('APPROVAL_CHANGED', 409);
            }
            $ap['status'] = 'EXECUTING';
            $ap['refund_request_ref'] = $storedRequest;
            $ap['refund_reference'] = $confirmed;
            $pdo->beginTransaction();
            if (admin_money_snapshot($pdo, $admin, $approvalId) !== [$ap, $req, $tx]) {
                throw new AdminMoneyError('APPROVAL_CHANGED', 409);
            }
        }
        $target = admin_approval_target($ap);
        $lead = null;
        if (in_array($ap['action_type'], ['AMOUNT_ACCEPT', 'AMOUNT_REFUND'], true)) {
            $q = $pdo->prepare('SELECT id, accepted_offer_id, service_title, state, service_location
                FROM leads WHERE assigned_job_id=? FOR UPDATE');
            $q->execute([$req['request_code']]);
            $lead = $q->fetch() ?: null;
            if ($lead && $lead['state'] !== 'OFFER_ACCEPTED') {
                throw new AdminMoneyError('LEAD_CHANGED', 409);
            }
            // Preserve the original quote in the approval and immutable agreement.
            $tx['amount_cents'] = (int)$ap['amount_kurus'];
            $pdo->prepare('UPDATE escrow_transactions SET amount_cents=?, payment_url=NULL WHERE id=?')
                ->execute([$tx['amount_cents'], $tx['id']]);
            $pdo->prepare('UPDATE service_requests SET agreed_amount_cents=? WHERE id=?')
                ->execute([$tx['amount_cents'], $req['id']]);
            if ($ap['action_type'] === 'AMOUNT_ACCEPT') {
                paytr_hold_payment($pdo, $tx, $req, $lead, $tx['provider_reference']);
            } else {
                paytr_fail_payment($pdo, $tx, $req, $lead);
            }
        }
        if ($ap['action_type'] !== 'AMOUNT_ACCEPT') {
            $pdo->prepare("UPDATE service_requests SET escrow_status = ?,
                released_milestones = IF(? = 'CUSTOMER_APPROVED_RELEASED', 3, released_milestones) WHERE id = ?")
                ->execute([$target, $target, $req['id']]);
            $pdo->prepare('UPDATE escrow_transactions SET status=?, refund_reference=? WHERE id=?')
                ->execute([$target === 'REFUNDED' ? 'REFUNDED_TO_CUSTOMER' : 'RELEASED_TO_MASTER',
                    $ap['refund_reference'], $tx['id']]);
        }
        ledger_close_job($pdo, (int)$req['id']);
        if (in_array($ap['action_type'], ['ESCROW_REFUND','AMOUNT_REFUND'], true)) {
            visit_notify($pdo, $req, 'İade tamamlandı',
                notification_money_tl((int)$ap['customer_refund_kurus']) . ' tutarında iadeyi ödeme kuruluşu doğruladı.');
        }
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
    if ($ap['action_type'] === 'AMOUNT_ACCEPT' && $lead !== null) {
        paytr_notify_accepted($pdo, $req, $lead);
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

/**
 * Verifies a late-payment refund reference with the payment provider before
 * bookkeeping it as REFUNDED_TO_CUSTOMER (FP-O10). Must run outside DB locks.
 */
function admin_verify_late_refund(array $tx, string $refundRef): void
{
    $provider = strtolower((string)($tx['provider'] ?? ''));
    $amount = (int)($tx['late_paid_amount_cents'] ?? 0);
    $oid = (string)($tx['provider_reference'] ?? '');
    if ($amount <= 0 || $oid === '') {
        throw new AdminMoneyError('LATE_REFUND_NOT_VERIFIED', 409);
    }
    try {
        $gw = payment_gateway_from_env($provider);
    } catch (Throwable) {
        throw new AdminMoneyError('LATE_REFUND_NOT_VERIFIED', 409);
    }
    if (!method_exists($gw, 'refundStatus')) {
        throw new AdminMoneyError('LATE_REFUND_NOT_VERIFIED', 409);
    }
    try {
        $found = $gw->refundStatus($oid, $amount, $refundRef, $amount, true);
    } catch (Throwable) {
        throw new AdminMoneyError('LATE_REFUND_NOT_VERIFIED', 409);
    }
    if ($found === null || !hash_equals($found, $refundRef)) {
        throw new AdminMoneyError('LATE_REFUND_NOT_VERIFIED', 409);
    }
}
