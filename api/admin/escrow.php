<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/admin-money.php';
require_once __DIR__ . '/../../includes/payments/gateway_factory.php';

admin_endpoint_headers();
$method  = admin_method();
$payload = $method === 'POST' ? read_json_body() : [];
$action  = admin_action($payload);
$pdo     = db();

/** 30/40/30 milestone split in integer kuruş; the last milestone absorbs rounding. */
function admin_milestones_kurus(int $totalKurus): array {
    $m1 = intdiv($totalKurus * 30 + 50, 100);
    $m2 = intdiv($totalKurus * 40 + 50, 100);
    return [$m1, $m2, $totalKurus - $m1 - $m2];
}

if ($method === 'GET') {
    if ($action === 'list') {
        require_admin_permission('escrow.view');
        $p = admin_pagination();
        $status = (string)($_GET['status'] ?? '');
        $sql = 'SELECT r.id, r.request_code, r.title, r.customer_id, r.master_id, r.agreed_amount_cents, r.escrow_status,
                       r.released_milestones, r.created_at, r.review_requested_at, r.visit_issue, r.visit_changed_at,
                       t.status AS tx_status, t.collected_kurus, t.installment_fee_kurus, t.amount_source
                FROM service_requests r LEFT JOIN escrow_transactions t ON t.service_request_id = r.id';
        $params = [];
        if (in_array($status, ['PENDING_PAYMENT', 'FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'CUSTOMER_APPROVED_RELEASED', 'DISPUTED', 'REFUNDED', 'PAYMENT_FAILED'], true)) {
            $sql .= ' WHERE r.escrow_status = :st';
            $params[':st'] = $status;
        }
        $sql .= " ORDER BY COALESCE(t.status = 'AMOUNT_REVIEW', 0) DESC,
                           (r.visit_issue IS NOT NULL AND r.escrow_status = 'FUNDS_HELD_IN_POOL') DESC,
                           (r.review_requested_at IS NOT NULL AND r.escrow_status = 'WORK_IN_PROGRESS') DESC,
                  r.id DESC LIMIT :lim OFFSET :off";
        $stmt = $pdo->prepare($sql);
        foreach ($params as $k => $v) {
            $stmt->bindValue($k, $v);
        }
        $stmt->bindValue(':lim', $p['limit'], PDO::PARAM_INT);
        $stmt->bindValue(':off', $p['offset'], PDO::PARAM_INT);
        $stmt->execute();
        $rows = [];
        foreach ($stmt->fetchAll() as $r) {
            $total = (int)$r['agreed_amount_cents'];
            $split = job_ledger_split($pdo,(int)$r['id'],$total,$r['created_at']);
            $rows[] = [
                'id'                  => (int)$r['id'],
                'request_code'        => (string)$r['request_code'],
                'title'               => (string)$r['title'],
                'customer_id'         => (int)$r['customer_id'],
                'master_id'           => $r['master_id'] !== null ? (int)$r['master_id'] : null,
                'total_kurus'         => $total,
                'pro_net_kurus'       => $split['net_kurus'],
                'platform_fee_kurus'  => $split['fee_kurus'],
                'milestones_kurus'    => admin_milestones_kurus($total),
                'released_milestones' => (int)$r['released_milestones'],
                'escrow_status'       => (string)$r['escrow_status'],
                'review_requested_at' => $r['escrow_status'] === 'WORK_IN_PROGRESS' ? $r['review_requested_at'] : null,
                'visit_issue' => $r['escrow_status'] === 'FUNDS_HELD_IN_POOL' ? $r['visit_issue'] : null,
                'visit_changed_at' => $r['visit_changed_at'],
                'tx_status'           => $r['tx_status'],
                'collected_kurus' => $r['collected_kurus'] === null ? null : (int)$r['collected_kurus'],
                'installment_fee_kurus' => $r['installment_fee_kurus'] === null ? null : (int)$r['installment_fee_kurus'],
                'amount_source' => $r['amount_source'],
                'created_at'          => (string)$r['created_at'],
            ];
        }
        json_response(['success' => true, 'rows' => $rows]);
    }

    if ($action === 'history') {
        require_admin_permission('escrow.view');
        $id = (int)($_GET['id'] ?? 0);
        $tx = $pdo->prepare('SELECT provider, provider_reference, amount_cents, status, created_at, updated_at FROM escrow_transactions WHERE service_request_id = :id ORDER BY id ASC');
        $tx->execute([':id' => $id]);
        $audit = $pdo->prepare(
            "SELECT action, admin_role, reason, created_at FROM admin_audit_log
             WHERE target_type = 'ESCROW' AND target_id = :id ORDER BY id ASC"
        );
        $audit->execute([':id' => (string)$id]);
        json_response(['success' => true, 'transactions' => $tx->fetchAll(), 'admin_actions' => $audit->fetchAll()]);
    }

    if ($action === 'approvals') {
        require_admin_permission('escrow.view');
        $stmt = $pdo->prepare(
            "SELECT d.id, d.action_type, d.service_request_id, d.amount_kurus, d.pro_net_kurus, d.platform_fee_kurus,
                    d.customer_refund_kurus, d.reason, d.status, d.created_at, d.requested_by_admin_id, a.full_name AS requested_by
             FROM admin_dual_approvals d JOIN admin_users a ON a.id = d.requested_by_admin_id
             WHERE d.status IN ('PENDING','EXECUTING') ORDER BY d.id ASC"
        );
        $stmt->execute();
        json_response(['success' => true, 'rows' => $stmt->fetchAll()]);
    }

    // Money taken for an order that had already closed (late 3DS success):
    // every row here must be refunded to the customer.
    if ($action === 'late_payments') {
        require_admin_permission('escrow.view');
        $stmt = $pdo->prepare(
            "SELECT t.id, t.provider, t.provider_reference, t.amount_cents, t.late_paid_amount_cents, t.late_paid_at,
                    t.refund_reference, t.status, r.id AS service_request_id, r.title, r.customer_id
             FROM escrow_transactions t JOIN service_requests r ON r.id = t.service_request_id
             WHERE t.status = 'LATE_PAID' ORDER BY t.late_paid_at ASC LIMIT 200"
        );
        $stmt->execute();
        json_response(['success' => true, 'rows' => $stmt->fetchAll()]);
    }

    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}

if ($method !== 'POST') {
    json_response(['success' => false, 'error' => 'METHOD_NOT_ALLOWED'], 405);
}

// The late payment was refunded in the provider's panel: verify the reference
// with the provider first (FP-O10), then record it under lock.
if ($action === 'mark_late_refunded') {
    $admin = require_admin_permission('escrow.request');
    require_admin_csrf($admin);
    $reason = require_admin_reason($payload);
    $txId = (int)($payload['transaction_id'] ?? 0);
    $refundRef = trim((string)($payload['refund_reference'] ?? ''));
    if (preg_match('/^[A-Za-z0-9_\-.:\/]{4,120}$/', $refundRef) !== 1) {
        json_response(['success' => false, 'error' => 'REFUND_REFERENCE_REQUIRED'], 422);
    }
    $pre = $pdo->prepare('SELECT t.id,t.provider,t.provider_reference,t.service_request_id,t.status,t.late_paid_amount_cents,r.customer_id,r.master_id FROM escrow_transactions t JOIN service_requests r ON r.id=t.service_request_id WHERE t.id=:id LIMIT 1');
    $pre->execute([':id' => $txId]);
    $preTx = $pre->fetch();
    if (!$preTx || $preTx['status'] !== 'LATE_PAID') {
        json_response(['success' => false, 'error' => 'NOT_A_LATE_PAYMENT'], 409);
    }
    admin_assert_not_party($admin, [(int)$preTx['customer_id'], $preTx['master_id'] !== null ? (int)$preTx['master_id'] : null]);
    try {
        admin_verify_late_refund($preTx, $refundRef);
    } catch (AdminMoneyError $e) {
        json_response(['success' => false, 'error' => $e->errorCode], $e->status);
    }
    $pdo->beginTransaction();
    try {
        $q = $pdo->prepare('SELECT id,service_request_id,status,late_paid_amount_cents FROM escrow_transactions WHERE id=:id FOR UPDATE');
        $q->execute([':id' => $txId]);
        $tx = $q->fetch();
        if (!$tx || $tx['status'] !== 'LATE_PAID') {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'NOT_A_LATE_PAYMENT'], 409);
        }
        $pdo->prepare("UPDATE escrow_transactions SET status='REFUNDED_TO_CUSTOMER',refund_reference=:ref WHERE id = :id AND status = 'LATE_PAID'")->execute([':ref' => $refundRef, ':id' => $txId]);
        ledger_close_job($pdo, (int)$tx['service_request_id']);
        admin_audit($admin, 'LATE_PAYMENT_REFUND_RECORDED', 'ESCROW', (string)$tx['service_request_id'], ['status' => 'LATE_PAID'], ['status' => 'REFUNDED_TO_CUSTOMER', 'refund_reference' => $refundRef, 'amount_kurus' => (int)$tx['late_paid_amount_cents']], $reason);
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    json_response(['success' => true]);
}

if ($action === 'request') {
    $admin = require_admin_permission('escrow.request');
    require_admin_csrf($admin);
    $idem = require_idempotency_key();
    $reason = require_admin_reason($payload);
    $type = (string)($payload['type'] ?? '');
    if (!in_array($type, ['ESCROW_RELEASE', 'ESCROW_REFUND', 'AMOUNT_ACCEPT', 'AMOUNT_REFUND'], true)) {
        json_response(['success' => false, 'error' => 'INVALID_TYPE'], 422);
    }
    $requestId = (int)($payload['service_request_id'] ?? 0);

    $pdo->beginTransaction();
    try {
        admin_bind_money_key($pdo,$admin,$idem,'escrow',$payload);
        $dup = $pdo->prepare('SELECT id, status FROM admin_dual_approvals WHERE idempotency_key = :k LIMIT 1');
        $dup->execute([':k' => $idem]);
        if ($existing = $dup->fetch()) {
            $pdo->rollBack();
            json_response(['success' => true, 'approval_id' => (int)$existing['id'], 'status' => $existing['status'], 'idempotent_replay' => true]);
        }
        $lock = $pdo->prepare('SELECT id, customer_id, master_id, agreed_amount_cents, escrow_status, created_at FROM service_requests WHERE id = :id FOR UPDATE');
        $lock->execute([':id' => $requestId]);
        $req = $lock->fetch();
        if (!$req) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'REQUEST_NOT_FOUND'], 404);
        }
        admin_assert_not_party($admin, [(int)$req['customer_id'], $req['master_id'] !== null ? (int)$req['master_id'] : null]);
        // A disputed job is settled only through the dispute center (four-eyes
        // decision there); a manual release here would leave the case open.
        if ($req['escrow_status'] === 'DISPUTED') {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'USE_DISPUTE_CENTER', 'message' => 'İtirazdaki iş Uyuşmazlık Merkezi üzerinden karara bağlanır.'], 409);
        }
        $review = in_array($type, ['AMOUNT_ACCEPT','AMOUNT_REFUND'], true);
        $quote = (int)$req['agreed_amount_cents'];
        $total = $quote;
        if ($review) {
            $q = $pdo->prepare("SELECT collected_kurus FROM escrow_transactions WHERE service_request_id=?
                AND status='AMOUNT_REVIEW' AND provider='PAYTR' AND webhook_verified=1 FOR UPDATE");
            $q->execute([$requestId]);
            $total = (int)$q->fetchColumn();
            if ($req['escrow_status'] !== 'PENDING_PAYMENT' || $total <= 0) {
                $pdo->rollBack();
                json_response(['success'=>false, 'error'=>'REVIEW_NOT_OPEN'], 409);
            }
        }
        $target = $type === 'ESCROW_RELEASE' ? 'CUSTOMER_APPROVED_RELEASED' : 'REFUNDED';
        if (!$review && !can_transition_escrow((string)$req['escrow_status'], $target)) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'INVALID_ESCROW_TRANSITION', 'from' => $req['escrow_status'], 'to' => $target], 409);
        }
        if ($type === 'AMOUNT_ACCEPT') {
            $split = checkout_split($total,job_fee_bps($pdo,$requestId,$req['created_at']));
            $net = $split['master'];
            $fee = $split['commission'];
            $refund = 0;
        } elseif ($type === 'ESCROW_RELEASE') {
            $split = job_ledger_split($pdo,$requestId,$total,$req['created_at']);
            $net = $split['net_kurus'];
            $fee = $split['fee_kurus'];
            $refund = 0;
        } else {
            $net = 0;
            $fee = 0;
            $refund = $total;
        }
        $ins = $pdo->prepare(
            'INSERT INTO admin_dual_approvals (idempotency_key, action_type, service_request_id, amount_kurus, pro_net_kurus, platform_fee_kurus, customer_refund_kurus, reason, requested_by_admin_id, review_quote_kurus)
             VALUES (:k, :t, :r, :amt, :net, :fee, :ref, :reason, :a, :quote)'
        );
        // One open approval per job (the job row is locked above).
        if (admin_job_has_open_approval($pdo, $requestId)) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'APPROVAL_ALREADY_OPEN'], 409);
        }
        try {
            $ins->execute([':quote'=>$review ? $quote : null, ':k' => $idem, ':t' => $type, ':r' => $requestId, ':amt' => $total, ':net' => $net, ':fee' => $fee, ':ref' => $refund, ':reason' => $reason, ':a' => $admin['id']]);
        } catch (PDOException $dupOpen) {
            // uq_dual_one_open: this job already has an open approval.
            if ($dupOpen->getCode() === '23000') {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'APPROVAL_ALREADY_OPEN'], 409);
            }
            throw $dupOpen;
        }
        $approvalId = (int)$pdo->lastInsertId();
        admin_audit($admin, $type . '_REQUESTED', 'ESCROW', (string)$requestId, ['escrow_status' => $req['escrow_status']],
            ['approval_id' => $approvalId, 'amount_kurus' => $total, 'pro_net_kurus' => $net, 'platform_fee_kurus' => $fee, 'customer_refund_kurus' => $refund], $reason);
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    json_response(['success' => true, 'approval_id' => $approvalId, 'status' => 'PENDING'], 201);
}

if ($action === 'approve') {
    $admin = require_admin_permission('escrow.approve');
    require_admin_csrf($admin);
    $idem = require_idempotency_key();
    $reason = require_admin_reason($payload);
    $approvalId = (int)($payload['approval_id'] ?? 0);
    $decision = (string)($payload['decision'] ?? '');
    if (!in_array($decision, ['execute', 'recover', 'reject'], true)) {
        json_response(['success' => false, 'error' => 'INVALID_DECISION'], 422);
    }

    $pdo->beginTransaction();
    try {
        admin_bind_money_key($pdo,$admin,$idem,'escrow',$payload);
        $lock = $pdo->prepare('SELECT * FROM admin_dual_approvals WHERE id = :id FOR UPDATE');
        $lock->execute([':id' => $approvalId]);
        $ap = $lock->fetch();
        // Recovery requires the original request and a different FINANCE administrator.
        $recover = $ap && $ap['status'] === 'EXECUTING' && $decision === 'recover';
        $finish = $ap && $ap['status'] === 'EXECUTING' && $ap['refund_reference'] !== null && $decision === 'execute';
        if (!$ap || (!$recover && !$finish && ($ap['status'] !== 'PENDING' || $decision === 'recover'))) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'APPROVAL_NOT_PENDING'], 409);
        }
        if ((int)$ap['requested_by_admin_id'] === $admin['id']) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'FOUR_EYES_REQUIRED', 'message' => 'Talebi oluşturan kişi onaylayamaz.'], 403);
        }
        $reqLock = $pdo->prepare('SELECT id, customer_id, master_id, escrow_status FROM service_requests WHERE id = :id FOR UPDATE');
        $reqLock->execute([':id' => (int)$ap['service_request_id']]);
        $req = $reqLock->fetch();
        if (!$req) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'REQUEST_NOT_FOUND'], 404);
        }
        admin_assert_not_party($admin, [(int)$req['customer_id'], $req['master_id'] !== null ? (int)$req['master_id'] : null]);

        if ($decision === 'reject') {
            $rej = $pdo->prepare("UPDATE admin_dual_approvals SET status = 'REJECTED', decided_by_admin_id = :a, decided_at = NOW() WHERE id = :id");
            $rej->execute([':a' => $admin['id'], ':id' => $approvalId]);
            admin_audit($admin, $ap['action_type'] . '_REJECTED', 'ESCROW', (string)$ap['service_request_id'], null, ['approval_id' => $approvalId, 'idempotency_key' => $idem], $reason);
            $pdo->commit();
            json_response(['success' => true, 'status' => 'REJECTED']);
        }

        if ((int)$ap['pro_net_kurus'] + (int)$ap['platform_fee_kurus'] + (int)$ap['customer_refund_kurus'] !== (int)$ap['amount_kurus']) {
            throw new RuntimeException('KURUS_CONSERVATION_VIOLATION');
        }
        // Execution (provider refund outside the transaction, finish-later
        // safe, one open approval per job) lives in includes/admin-money.php.
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    try {
        admin_execute_approval($pdo, $admin, $approvalId, $idem, $reason);
    } catch (AdminMoneyError $e) {
        json_response(['success' => false, 'error' => $e->errorCode], $e->status);
    }
    // The panel executes dispute decisions from this queue too.
    admin_notify_dispute_resolved($pdo, $approvalId);
    json_response(['success' => true, 'status' => 'EXECUTED']);
}

json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
