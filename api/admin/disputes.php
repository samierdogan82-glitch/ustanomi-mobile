<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/notifications.php';
require_once __DIR__ . '/../../includes/escrow-jobs.php';
require_once __DIR__ . '/../../includes/payments/gateway_factory.php';
require_once __DIR__ . '/../../includes/admin-money.php';

admin_endpoint_headers();
$method  = admin_method();
$payload = $method === 'POST' ? read_json_body() : [];
$action  = admin_action($payload);
$pdo     = db();

/** @return array{wet_signature:bool, cargo_waybill:bool, before_photo:bool, after_photo:bool, documents:list<array<string,mixed>>} */
function admin_dispute_evidence(PDO $pdo, int $requestId): array {
    $stmt = $pdo->prepare('SELECT id, doc_category, detected_mime, created_at FROM uploaded_documents WHERE service_request_id = :id ORDER BY id ASC');
    $stmt->execute([':id' => $requestId]);
    $docs = $stmt->fetchAll();
    $has = static fn(string $cat): bool => count(array_filter($docs, static fn(array $d): bool => $d['doc_category'] === $cat)) > 0;
    return [
        'wet_signature' => $has('WET_SIGNATURE'),
        'cargo_waybill' => $has('CARGO_WAYBILL'),
        'before_photo'  => $has('BEFORE_PHOTO') || $has('SITE_PHOTO'),
        'after_photo'   => $has('AFTER_PHOTO'),
        'documents'     => $docs,
    ];
}

if ($method === 'GET' && $action === 'list') {
    require_admin_permission('disputes.view');
    $stmt = $pdo->prepare(
        "SELECT r.id, r.request_code, r.title, r.customer_id, r.master_id, r.agreed_amount_cents, r.created_at,
                c.reason_code, c.description, c.pro_reply, c.replied_at, c.created_at AS disputed_at,
                (SELECT a.id FROM admin_dual_approvals a WHERE a.service_request_id = r.id
                   AND a.action_type = 'DISPUTE_DECISION' AND a.status = 'PENDING' ORDER BY a.id DESC LIMIT 1) AS open_approval_id
         FROM service_requests r LEFT JOIN dispute_cases c ON c.service_request_id = r.id
         WHERE r.escrow_status = 'DISPUTED' ORDER BY r.id ASC LIMIT 200"
    );
    $stmt->execute();
    $rows = [];
    foreach ($stmt->fetchAll() as $r) {
        $evidence = admin_dispute_evidence($pdo, (int)$r['id']);
        $total = (int)$r['agreed_amount_cents'];
        $feeBps = admin_escrow_fee_bps_at((string)$r['created_at']);
        $suggestion = $total > 0 ? admin_suggest_dispute_decision($total, $evidence, 0, $feeBps) : null;
        $rows[] = [
            'id'           => (int)$r['id'],
            'request_code' => (string)$r['request_code'],
            'title'        => (string)$r['title'],
            'customer_id'  => (int)$r['customer_id'],
            'master_id'    => $r['master_id'] !== null ? (int)$r['master_id'] : null,
            'total_kurus'  => $total,
            // The rate the job was sold at; the panel previews splits with it.
            'fee_bps'      => $feeBps,
            'evidence'     => $evidence,
            'suggestion'   => $suggestion,
            'case'         => $r['reason_code'] === null ? null : [
                'reason_code'  => (string)$r['reason_code'],
                'reason_label' => dispute_reason_label((string)$r['reason_code']),
                'description'  => (string)$r['description'],
                'pro_reply'    => $r['pro_reply'] !== null ? (string)$r['pro_reply'] : null,
                'replied_at'   => $r['replied_at'],
                'disputed_at'  => $r['disputed_at'],
            ],
            'open_approval_id' => $r['open_approval_id'] !== null ? (int)$r['open_approval_id'] : null,
        ];
    }
    json_response(['success' => true, 'rows' => $rows]);
}

// Evidence file of a job that is (or was) in the dispute center. Same file
// checks as the KYC viewer; every view is audited.
if ($method === 'GET' && $action === 'document') {
    $admin = require_admin_permission('disputes.view');
    $docId = (int)($_GET['id'] ?? 0);
    $stmt = $pdo->prepare(
        "SELECT d.stored_filename, d.detected_mime, d.service_request_id FROM uploaded_documents d
         JOIN service_requests r ON r.id = d.service_request_id
         WHERE d.id = :id AND (r.escrow_status = 'DISPUTED'
               OR EXISTS (SELECT 1 FROM dispute_cases c WHERE c.service_request_id = r.id))
         LIMIT 1"
    );
    $stmt->execute([':id' => $docId]);
    $doc = $stmt->fetch();
    // api/upload_document.php stores evidence here (web access denied by .htaccess).
    if (!$doc || !preg_match('/^[a-f0-9]{32}\.(jpg|png|webp|pdf)$/', (string)$doc['stored_filename'])) {
        json_response(['success' => false, 'error' => 'DOCUMENT_NOT_FOUND'], 404);
    }
    $path = dirname(__DIR__, 2) . '/uploads/documents/' . $doc['stored_filename'];
    if (!is_file($path)) {
        json_response(['success' => false, 'error' => 'DOCUMENT_NOT_FOUND'], 404);
    }
    admin_audit($admin, 'DISPUTE_DOCUMENT_VIEWED', 'ESCROW', (string)$doc['service_request_id'], null, ['document_id' => $docId], '');
    header('Content-Type: ' . (string)$doc['detected_mime']);
    header('Content-Disposition: inline; filename="dispute-' . $docId . '"');
    header('Cache-Control: no-store');
    header('X-Content-Type-Options: nosniff');
    readfile($path);
    exit;
}

if ($method === 'GET' && $action === 'decisions') {
    require_admin_permission('disputes.view');
    $stmt = $pdo->prepare(
        'SELECT d.service_request_id, d.total_kurus, d.suggested_decision, d.final_decision, d.customer_refund_kurus,
                d.pro_payout_kurus, d.platform_fee_kurus, d.reason, d.created_at, a.full_name AS decided_by
         FROM escrow_dispute_decisions d JOIN admin_users a ON a.id = d.decided_by_admin_id
         ORDER BY d.id DESC LIMIT 200'
    );
    $stmt->execute();
    json_response(['success' => true, 'rows' => $stmt->fetchAll()]);
}

if ($method !== 'POST' || !in_array($action, ['decide', 'approve_decision', 'reject_decision'], true)) {
    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}

$admin = require_admin_permission('disputes.decide');
require_admin_csrf($admin);
$idem = require_idempotency_key();
$reason = require_admin_reason($payload);

// Second FINANCE admin: execute or reject a proposed decision (four-eyes).
if ($action === 'approve_decision' || $action === 'reject_decision') {
    $approvalId = (int)($payload['approval_id'] ?? 0);
    if ($action === 'reject_decision') {
        $pdo->beginTransaction();
        $q = $pdo->prepare("SELECT id, service_request_id, requested_by_admin_id FROM admin_dual_approvals
            WHERE id = :id AND action_type = 'DISPUTE_DECISION' AND status = 'PENDING' FOR UPDATE");
        $q->execute([':id' => $approvalId]);
        $ap = $q->fetch();
        if (!$ap) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'APPROVAL_NOT_PENDING'], 409);
        }
        if ((int)$ap['requested_by_admin_id'] === (int)$admin['id']) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'FOUR_EYES_REQUIRED'], 403);
        }
        $pdo->prepare("UPDATE admin_dual_approvals SET status = 'REJECTED', decided_by_admin_id = :a, decided_at = NOW() WHERE id = :id")
            ->execute([':a' => $admin['id'], ':id' => $approvalId]);
        admin_audit($admin, 'DISPUTE_DECISION_REJECTED', 'ESCROW', (string)$ap['service_request_id'], null, ['approval_id' => $approvalId, 'idempotency_key' => $idem], $reason);
        $pdo->commit();
        json_response(['success' => true, 'status' => 'REJECTED']);
    }
    $kind = $pdo->prepare("SELECT action_type FROM admin_dual_approvals WHERE id = :id");
    $kind->execute([':id' => $approvalId]);
    if ($kind->fetchColumn() !== 'DISPUTE_DECISION') {
        json_response(['success' => false, 'error' => 'APPROVAL_NOT_FOUND'], 404);
    }
    try {
        admin_execute_approval($pdo, $admin, $approvalId, $idem, $reason);
    } catch (AdminMoneyError $e) {
        json_response(['success' => false, 'error' => $e->errorCode], $e->status);
    }
    $d = $pdo->prepare('SELECT r.customer_id, r.master_id, r.title, d.final_decision, d.customer_refund_kurus, d.pro_payout_kurus, d.service_request_id
        FROM escrow_dispute_decisions d JOIN service_requests r ON r.id = d.service_request_id
        JOIN admin_dual_approvals a ON a.service_request_id = d.service_request_id AND a.id = :ap');
    $d->execute([':ap' => $approvalId]);
    $row = $d->fetch();
    if ($row) {
        notify_marketplace($pdo, [(int)$row['customer_id'], $row['master_id'] !== null ? (int)$row['master_id'] : null], 0, 'JOB_RESOLVED', [
            'jobTitle'    => (string)$row['title'],
            'jobCode'     => (string)$row['service_request_id'],
            'decision'    => (string)$row['final_decision'],
            'refundKurus' => (int)$row['customer_refund_kurus'],
            'payoutKurus' => (int)$row['pro_payout_kurus'],
        ]);
    }
    json_response(['success' => true, 'status' => 'EXECUTED']);
}

// First FINANCE admin: propose. Nothing moves until a second admin approves.
$requestId = (int)($payload['service_request_id'] ?? 0);
$final = (string)($payload['final_decision'] ?? '');
$completionPct = (int)($payload['completion_pct'] ?? 0);
if (!in_array($final, ['RELEASE_FULL_TO_PRO', 'PARTIAL_SETTLEMENT', 'FULL_REFUND_TO_CUSTOMER'], true)) {
    json_response(['success' => false, 'error' => 'INVALID_DECISION'], 422);
}
if ($final === 'PARTIAL_SETTLEMENT' && ($completionPct < 1 || $completionPct > 99)) {
    json_response(['success' => false, 'error' => 'COMPLETION_PCT_REQUIRED'], 422);
}

$pdo->beginTransaction();
try {
    $dup = $pdo->prepare('SELECT id, status FROM admin_dual_approvals WHERE idempotency_key = :k LIMIT 1');
    $dup->execute([':k' => $idem]);
    if ($prev = $dup->fetch()) {
        $pdo->rollBack();
        json_response(['success' => true, 'approval_id' => (int)$prev['id'], 'status' => $prev['status'], 'idempotent_replay' => true]);
    }
    $lock = $pdo->prepare('SELECT id, customer_id, master_id, title, agreed_amount_cents, escrow_status, created_at FROM service_requests WHERE id = :id FOR UPDATE');
    $lock->execute([':id' => $requestId]);
    $req = $lock->fetch();
    if (!$req || $req['escrow_status'] !== 'DISPUTED') {
        $pdo->rollBack();
        json_response(['success' => false, 'error' => 'DISPUTE_NOT_OPEN'], 409);
    }
    admin_assert_not_party($admin, [(int)$req['customer_id'], $req['master_id'] !== null ? (int)$req['master_id'] : null]);

    $total = (int)$req['agreed_amount_cents'];
    $feeBps = admin_escrow_fee_bps_at((string)$req['created_at']);
    $suggestion = admin_suggest_dispute_decision($total, admin_dispute_evidence($pdo, $requestId), $completionPct, $feeBps);
    if ($final === 'RELEASE_FULL_TO_PRO') {
        $s = admin_split_kurus($total, $feeBps);
        [$refund, $pro, $fee] = [0, $s['net_kurus'], $s['fee_kurus']];
    } elseif ($final === 'PARTIAL_SETTLEMENT') {
        $proGross = intdiv($total * $completionPct + 50, 100);
        $s = admin_split_kurus($proGross, $feeBps);
        [$refund, $pro, $fee] = [$total - $proGross, $s['net_kurus'], $s['fee_kurus']];
    } else {
        [$refund, $pro, $fee] = [$total, 0, 0];
    }
    if ($refund + $pro + $fee !== $total) {
        throw new RuntimeException('KURUS_CONSERVATION_VIOLATION');
    }
    // One open approval per job (the job row is locked above).
    if (admin_job_has_open_approval($pdo, $requestId)) {
        $pdo->rollBack();
        json_response(['success' => false, 'error' => 'APPROVAL_ALREADY_OPEN'], 409);
    }
    try {
        $pdo->prepare(
            'INSERT INTO admin_dual_approvals (idempotency_key, action_type, service_request_id, amount_kurus, pro_net_kurus, platform_fee_kurus,
                customer_refund_kurus, dispute_final_decision, suggested_decision, reason, requested_by_admin_id)
             VALUES (:k, "DISPUTE_DECISION", :r, :amt, :pro, :fee, :ref, :fin, :sug, :reason, :a)'
        )->execute([':k' => $idem, ':r' => $requestId, ':amt' => $total, ':pro' => $pro, ':fee' => $fee, ':ref' => $refund,
            ':fin' => $final, ':sug' => (string)$suggestion['decision'], ':reason' => $reason, ':a' => $admin['id']]);
    } catch (PDOException $dupOpen) {
        if ($dupOpen->getCode() === '23000') {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'APPROVAL_ALREADY_OPEN'], 409);
        }
        throw $dupOpen;
    }
    $approvalId = (int)$pdo->lastInsertId();
    admin_audit($admin, 'DISPUTE_DECISION_REQUESTED', 'ESCROW', (string)$requestId, ['escrow_status' => 'DISPUTED', 'suggested' => $suggestion['decision']],
        ['approval_id' => $approvalId, 'final_decision' => $final, 'customer_refund_kurus' => $refund, 'pro_payout_kurus' => $pro, 'platform_fee_kurus' => $fee], $reason);
    $pdo->commit();
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    throw $e;
}
json_response(['success' => true, 'approval_id' => $approvalId, 'status' => 'PENDING',
    'final_decision' => $final, 'customer_refund_kurus' => $refund, 'pro_payout_kurus' => $pro, 'platform_fee_kurus' => $fee], 201);
