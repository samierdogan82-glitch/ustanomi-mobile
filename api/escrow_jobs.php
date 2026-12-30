<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/paid-visits.php';
require_once __DIR__ . '/../includes/finance-ledger.php';
require_once __DIR__ . '/../includes/escrow-jobs.php';
require_once __DIR__ . '/../includes/video-upload.php'; // uploads_public_base()

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

/**
 * Loads the job and checks that the viewer is a party (or admin).
 *
 * @return array<string,mixed> service_requests row
 */
function dispute_job_for(PDO $pdo, array $user, int $requestId, bool $lock = false): array
{
    $stmt = $pdo->prepare(
        'SELECT id, customer_id, master_id, title, agreed_amount_cents, escrow_status
         FROM service_requests WHERE id = :id LIMIT 1' . ($lock ? ' FOR UPDATE' : '')
    );
    $stmt->execute([':id' => $requestId]);
    $req = $stmt->fetch();
    if (!$req) {
        throw new RuntimeException('İş kaydı bulunamadı.');
    }
    $isParty = (int)$req['customer_id'] === (int)$user['id'] || (int)($req['master_id'] ?? 0) === (int)$user['id'];
    if (!$isParty) {
        log_security_audit('IDOR_DISPUTE_BLOCKED', 'SERVICE_REQUEST', (string)$requestId);
        throw new RuntimeException('Bu işin itirazını görme yetkiniz yok.');
    }
    return $req;
}

/** Payment reference and time of the held/released/refunded transaction. */
const ESCROW_RECEIPT_COLUMNS = "(SELECT et.provider_reference FROM escrow_transactions et WHERE et.service_request_id = r.id AND et.status <> 'FAILED' ORDER BY et.id DESC LIMIT 1) AS payment_reference,
                    (SELECT et.created_at FROM escrow_transactions et WHERE et.service_request_id = r.id AND et.status <> 'FAILED' ORDER BY et.id DESC LIMIT 1) AS paid_at,
                    (SELECT u.full_name FROM users u WHERE u.id = r.master_id) AS pro_name,
                    (SELECT psp.handle FROM pro_social_profiles psp WHERE psp.user_id = r.master_id LIMIT 1) AS pro_handle,
                    (SELECT u.full_name FROM users u WHERE u.id = r.customer_id) AS customer_name";

/** @return array<string,mixed>|null dispute_cases row */
function dispute_case_row(PDO $pdo, int $requestId): ?array
{
    $stmt = $pdo->prepare(
        'SELECT id, service_request_id, opened_by_user_id, reason_code, description, status, pro_reply,
                replied_at, resolved_at, decision_note, created_at
         FROM dispute_cases WHERE service_request_id = :id LIMIT 1'
    );
    $stmt->execute([':id' => $requestId]);
    $row = $stmt->fetch();
    return $row ?: null;
}

// Receipt + the particulars agreed at checkout, for either party of the job.
if ($method === 'GET' && (string)($_GET['action'] ?? '') === 'receipt') {
    $user      = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
    $requestId = (int)($_GET['jobId'] ?? 0);
    if ($requestId <= 0) {
        json_response(['success' => false, 'message' => 'Geçersiz iş kimliği.'], 400);
    }
    $pdo = db();
    try {
        $req = dispute_job_for($pdo, $user, $requestId);
    } catch (RuntimeException $ex) {
        json_response(['success' => false, 'message' => 'Bu işin makbuzunu görme yetkiniz yok.'], 403);
    }
    $pay = $pdo->prepare(
        "SELECT provider_reference, amount_cents, status, created_at FROM escrow_transactions
         WHERE service_request_id = :id AND status NOT IN ('PENDING', 'FAILED') ORDER BY id DESC LIMIT 1"
    );
    $pay->execute([':id' => $requestId]);
    $payment = $pay->fetch() ?: null;
    $ag = $pdo->prepare('SELECT snapshot_json, snapshot_sha256, accepted_at FROM checkout_agreements WHERE service_request_id = :id LIMIT 1');
    $ag->execute([':id' => $requestId]);
    $agreement = $ag->fetch() ?: null;
    if ($payment === null) {
        json_response(['success' => false, 'errorCode' => 'NOT_PAID', 'message' => 'Bu iş için tamamlanmış bir ödeme yok.'], 404);
    }
    json_response([
        'success'      => true,
        'jobId'        => $requestId,
        'escrowStatus' => (string)$req['escrow_status'],
        'payment'      => [
            'reference'   => (string)$payment['provider_reference'],
            'amountKurus' => (int)$payment['amount_cents'],
            'status'      => (string)$payment['status'],
            'paidAt'      => (string)$payment['created_at'],
        ],
        // Jobs paid before 2026_12_26_checkout_agreements have no stored copy.
        'agreement'    => $agreement === null ? null : [
            'snapshot'   => json_decode((string)$agreement['snapshot_json'], true),
            'sha256'     => (string)$agreement['snapshot_sha256'],
            'acceptedAt' => (string)$agreement['accepted_at'],
        ],
    ]);
}

if ($method === 'GET' && (string)($_GET['action'] ?? '') === 'dispute') {
    $user      = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
    $requestId = (int)($_GET['jobId'] ?? $_GET['request_id'] ?? 0);
    if ($requestId <= 0) {
        json_response(['success' => false, 'message' => 'Geçersiz iş kimliği.'], 400);
    }
    $pdo = db();
    try {
        $req = dispute_job_for($pdo, $user, $requestId);
    } catch (RuntimeException $ex) {
        json_response(['success' => false, 'message' => e($ex->getMessage())], 403);
    }

    $case = dispute_case_row($pdo, $requestId);

    $docs = $pdo->prepare(
        "SELECT id, uploader_user_id, stored_filename, detected_mime, created_at
         FROM uploaded_documents
         WHERE service_request_id = :id AND doc_category = 'DAMAGE_REPORT'
         ORDER BY id ASC LIMIT 50"
    );
    $docs->execute([':id' => $requestId]);
    $base = uploads_public_base();
    $viewerId = (int)$user['id'];
    $evidence = [];
    foreach ($docs->fetchAll() as $d) {
        $uploaderId = (int)$d['uploader_user_id'];
        $evidence[] = [
            'id'             => (int)$d['id'],
            'uploaderUserId' => $uploaderId,
            'mine'           => $viewerId > 0 && $uploaderId === $viewerId,
            // Access-checked (api/media.php): only the job's two parties.
            'url'            => $base . '/api/media.php?doc=' . (string)$d['stored_filename'],
            'mime'           => e((string)$d['detected_mime']),
            'createdAt'      => e((string)$d['created_at']),
        ];
    }
    $quota = dispute_evidence_quota_for($evidence, $viewerId);

    $dec = $pdo->prepare(
        'SELECT final_decision, customer_refund_kurus, pro_payout_kurus, platform_fee_kurus, reason, created_at
         FROM escrow_dispute_decisions WHERE service_request_id = :id LIMIT 1'
    );
    $dec->execute([':id' => $requestId]);
    $decisionRow = $dec->fetch() ?: null;

    // The job itself, so the screen works for a job beyond the list's first 100.
    $jr = $pdo->prepare('SELECT r.id, r.request_code, r.customer_id, r.master_id, r.category, r.city, r.district, r.service_location, r.visit_kind,
                                r.title, r.description, r.agreed_amount_cents, r.escrow_status, r.work_done_at, r.created_at
                         FROM service_requests r WHERE r.id = :id');
    $jr->execute([':id' => $requestId]);
    $jobRow = $jr->fetch() ?: null;

    json_response([
        'success'      => true,
        'jobId'        => $requestId,
        'escrowStatus' => e((string)$req['escrow_status']),
        'job'          => $jobRow === null ? null : [
            'id'                  => (int)$jobRow['id'],
            'request_code'        => e((string)$jobRow['request_code']),
            'customer_id'         => (int)$jobRow['customer_id'],
            'master_id'           => $jobRow['master_id'] !== null ? (int)$jobRow['master_id'] : null,
            'category'            => e((string)$jobRow['category']),
            'city'                => e((string)$jobRow['city']),
            'district'            => e((string)$jobRow['district']),
            'service_location'    => $jobRow['service_location'],
            'visit_kind'          => $jobRow['visit_kind'],
            'title'               => e((string)$jobRow['title']),
            'description'         => e((string)$jobRow['description']),
            'agreed_amount_cents' => (int)$jobRow['agreed_amount_cents'],
            'escrow_status'       => e((string)$jobRow['escrow_status']),
            'created_at'          => (string)$jobRow['created_at'],
            'work_done_at'        => $jobRow['work_done_at'] !== null ? (string)$jobRow['work_done_at'] : null,
            'review_after_days'   => ESCROW_REVIEW_AFTER_DAYS,
        ],
        'case'         => $case === null ? null : [
            'id'             => (int)$case['id'],
            'jobId'          => $requestId,
            'openedByUserId' => (int)$case['opened_by_user_id'],
            'reasonCode'     => e((string)$case['reason_code']),
            'reasonLabel'    => dispute_reason_label((string)$case['reason_code']),
            'description'    => e((string)$case['description']),
            'status'         => e((string)$case['status']),
            'proReply'       => $case['pro_reply'] === null ? null : e((string)$case['pro_reply']),
            'repliedAt'      => $case['replied_at'] === null ? null : e((string)$case['replied_at']),
            'resolvedAt'     => $case['resolved_at'] === null ? null : e((string)$case['resolved_at']),
            'decisionNote'   => $case['decision_note'] === null ? null : e((string)$case['decision_note']),
            'createdAt'      => e((string)$case['created_at']),
        ],
        'evidence'          => $evidence,
        'myEvidenceCount'   => $quota['myEvidenceCount'],
        'evidenceMax'       => $quota['evidenceMax'],
        'evidenceRemaining' => $quota['evidenceRemaining'],
        'decision'          => $decisionRow === null ? null : [
            'finalDecision' => e((string)$decisionRow['final_decision']),
            'refundKurus'   => (int)$decisionRow['customer_refund_kurus'],
            'payoutKurus'   => (int)$decisionRow['pro_payout_kurus'],
            'feeKurus'      => (int)$decisionRow['platform_fee_kurus'],
            'reason'        => e((string)$decisionRow['reason']),
            'createdAt'     => e((string)$decisionRow['created_at']),
        ],
        'timeline'     => $case === null ? [] : dispute_timeline($case, $decisionRow),
    ]);
}

if ($method === 'GET') {
    $user = require_authenticated_user(['CUSTOMER', 'MASTER']);

    // Both party queries below already restrict r to the current user. Check payment in the same read.
    $confirmed = local_environment()
        ? "(et.provider = 'FAKE' OR et.webhook_verified = 1)"
        : "(et.provider <> 'FAKE' AND et.webhook_verified = 1)";
    $addressColumn = "(SELECT la.private_address FROM checkout_agreements a
        JOIN lead_addresses la ON la.lead_id = a.lead_id
        JOIN escrow_transactions et ON et.service_request_id = a.service_request_id
        WHERE a.service_request_id = r.id AND r.customer_id = a.customer_user_id
        AND r.master_id = a.pro_user_id AND r.visit_end_at IS NOT NULL
        AND r.escrow_status IN ('FUNDS_HELD_IN_POOL','WORK_IN_PROGRESS')
        AND (r.visit_issue IS NULL OR r.visit_issue NOT IN ('CANCELLED','PRO_ABSENT'))
        AND et.status = 'HELD' AND $confirmed LIMIT 1) AS private_address";

    if ($user['role'] === 'MASTER') {
        $stmt = db()->prepare(
            'SELECT r.id, r.request_code, r.customer_id, r.master_id, r.category, r.city, r.district, r.service_location, r.visit_kind,
                    r.title, r.description, r.agreed_amount_cents, r.escrow_status, r.work_done_at, r.created_at,
                    ' . VISIT_COLUMNS . ', ' . ESCROW_RECEIPT_COLUMNS . ', ' . $addressColumn . '
             FROM service_requests r
             WHERE r.master_id = :master_id OR r.customer_id = :customer_id
             ORDER BY r.created_at DESC
             LIMIT 100'
        );
        // A pro also sees the jobs they ordered as a customer (before becoming a pro).
        $stmt->execute([':master_id' => $user['id'], ':customer_id' => $user['id']]);
    } else {
        $stmt = db()->prepare(
            'SELECT r.id, r.request_code, r.customer_id, r.master_id, r.category, r.city, r.district, r.service_location, r.visit_kind,
                    r.title, r.description, r.agreed_amount_cents, r.escrow_status, r.work_done_at, r.created_at,
                    ' . VISIT_COLUMNS . ', ' . ESCROW_RECEIPT_COLUMNS . ', ' . $addressColumn . '
             FROM service_requests r
             WHERE r.customer_id = :customer_id
             ORDER BY r.created_at DESC
             LIMIT 100'
        );
        $stmt->execute([':customer_id' => $user['id']]);
    }

    $items = [];
    header('Cache-Control: private, no-store');
    foreach ($stmt->fetchAll() as $row) {
        $items[] = [
            'private_address'     => $row['private_address'] ?? null,
            'id'                  => (int)$row['id'],
            'request_code'        => e((string)$row['request_code']),
            'customer_id'         => (int)$row['customer_id'],
            'master_id'           => $row['master_id'] !== null ? (int)$row['master_id'] : null,
            'category'            => e((string)$row['category']),
            'city'                => e((string)$row['city']),
            'district'            => e((string)$row['district']),
            'service_location'    => $row['service_location'],
            'visit_kind'          => $row['visit_kind'],
            'title'               => e((string)$row['title']),
            'description'         => e((string)$row['description']),
            'agreed_amount_cents' => (int)$row['agreed_amount_cents'],
            'escrow_status'       => e((string)$row['escrow_status']),
            'created_at'          => e((string)$row['created_at']),
            // The review deadline never authorizes payment.
            'work_done_at'        => $row['work_done_at'] !== null ? (string)$row['work_done_at'] : null,
            'review_after_days'   => ESCROW_REVIEW_AFTER_DAYS,
            'visit'               => visit_details($row),
            // Receipt: the payment's reference and time (escrow_transactions).
            'payment_reference'   => $row['payment_reference'] !== null ? e((string)$row['payment_reference']) : null,
            'paid_at'             => $row['paid_at'] !== null ? (string)$row['paid_at'] : null,
            // Who is on the other side of the job (both are parties of it).
            'pro_name'            => $row['pro_name'] !== null ? e((string)$row['pro_name']) : null,
            'pro_handle'          => $row['pro_handle'] !== null && (string)$row['pro_handle'] !== '' ? e((string)$row['pro_handle']) : null,
            'customer_name'       => $row['customer_name'] !== null ? e((string)$row['customer_name']) : null,
        ];
    }

    json_response(['success' => true, 'requests' => $items]);
}

if ($method !== 'POST') {
    json_response(['success' => false, 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);

$action = trim((string)($payload['action'] ?? 'create_request'));

if ($action === 'create_request') {
    // Retired: jobs are created only by checkout.php from an accepted offer
    // (server-computed amount, assigned pro). A free-form job with a client
    // amount and no pro was a way to fake "held" work.
    require_authenticated_user(['CUSTOMER', 'MASTER']);
    json_response(['success' => false, 'message' => 'İşler yalnız teklif kabulüyle oluşturulur.'], 410);
}

// Notify the customer once. The scheduled review never releases money.
if ($action === 'mark_done') {
    $user      = require_authenticated_user(['MASTER']);
    $requestId = (int)($payload['request_id'] ?? 0);
    enforce_waf_rate_limit('escrow_mark_done', 20, 3600);
    $pdo = db();
    $q = $pdo->prepare('SELECT id, customer_id, master_id, title, escrow_status, work_done_at FROM service_requests WHERE id = :id');
    $q->execute([':id' => $requestId]);
    $req = $q->fetch();
    if (!$req || (int)($req['master_id'] ?? 0) !== (int)$user['id']) {
        json_response(['success' => false, 'message' => 'İş kaydı bulunamadı.'], 404);
    }
    if ($req['escrow_status'] !== 'WORK_IN_PROGRESS') {
        json_response(['success' => false, 'message' => 'Yalnız devam eden iş için bildirilebilir.'], 409);
    }
    if ($req['work_done_at'] === null) {
        $mark = $pdo->prepare("UPDATE service_requests SET work_done_at = UTC_TIMESTAMP() WHERE id = :id AND escrow_status = 'WORK_IN_PROGRESS' AND work_done_at IS NULL");
        $mark->execute([':id' => $requestId]);
        if ($mark->rowCount() !== 1) {
            json_response(['success' => false, 'message' => 'İşin durumu değişti. Lütfen yenileyin.'], 409);
        }
        notify_marketplace($pdo, [(int)$req['customer_id']], (int)$user['id'], 'JOB_DONE', [
            'jobTitle' => (string)$req['title'], 'jobCode' => (string)$requestId, 'proName' => (string)($user['full_name'] ?? ''),
        ]);
        log_security_audit('ESCROW_WORK_DONE', 'SERVICE_REQUEST', (string)$requestId);
    }
    json_response(['success' => true, 'request_id' => $requestId, 'escrow_status' => 'WORK_IN_PROGRESS', 'work_done' => true]);
}

if ($action === 'transition_escrow' || $action === 'visit') {
    $user      = require_authenticated_user(['CUSTOMER', 'MASTER']);
    $requestId = (int)($payload['request_id'] ?? 0);
    $nextState = $action === 'visit' ? 'VISIT' : trim((string)($payload['next_status'] ?? ''));

    if ($requestId <= 0 || $nextState === '') {
        json_response(['success' => false, 'message' => 'Geçersiz iş kimliği veya hedef durum.'], 400);
    }

    // A dispute needs a reason and a description; checked before the lock.
    if ($nextState === 'DISPUTED') {
        $errors = dispute_payload_errors($payload);
        if ($errors !== []) {
            json_response(['success' => false, 'message' => e(reset($errors)), 'errors' => $errors], 400);
        }
    }

    $pdo = db();
    if ($action === 'visit') {
        $pdo->exec('SET TRANSACTION ISOLATION LEVEL READ COMMITTED');
    }
    $pdo->beginTransaction();

    try {
        $stmt = $pdo->prepare(
            'SELECT r.id, r.customer_id, r.master_id, r.title, r.created_at, r.agreed_amount_cents, r.escrow_status, ' . VISIT_COLUMNS . '
             FROM service_requests r
             WHERE r.id = :id
             LIMIT 1
             FOR UPDATE'
        );
        $stmt->execute([':id' => $requestId]);
        $req = $stmt->fetch();

        if (!$req) {
            throw new RuntimeException('İş kaydı bulunamadı.');
        }

        if ($action === 'visit') {
            visit_change($pdo, $req, (int)$user['id'], $payload);
            $pdo->commit();
            json_response(['success' => true, 'request_id' => $requestId]);
        }
        $currentStatus = (string)$req['escrow_status'];
        if (!can_transition_escrow($currentStatus, $nextState)) {
            throw new RuntimeException('Ödeme durumu bu işlem için uygun değil.');
        }

        // Anti-IDOR + which moves the app may make at all. Paying
        // (FUNDS_HELD_IN_POOL) is only the signed webhook's; refunds only the
        // admin panel's. Every other caller and target is refused here.
        $denied = escrow_transition_denied($req, (string)$user['role'], (int)$user['id'], $currentStatus, $nextState);
        if ($denied !== null) {
            log_security_audit('IDOR_ESCROW_TRANSITION_BLOCKED', 'SERVICE_REQUEST', (string)$requestId,
                ['attempted_state' => $nextState, 'reason' => $denied]);
            $pdo->rollBack();
            // 403 for "not yours / not from the app", 409 for "not now".
            json_response(['success' => false, 'errorCode' => $denied, 'message' => match ($denied) {
                'NOT_FROM_APP' => 'Bu durum değişikliği uygulamadan yapılamaz.',
                'NOT_PARTY'    => 'Bu iş üzerinde bu işlemi yapma yetkiniz yok.',
                default        => 'Bu işlem işin şu anki durumunda yapılamaz.',
            }], $denied === 'INVALID_TRANSITION' ? 409 : 403);
        }

        if ($nextState === 'DISPUTED' && (int)$req['customer_id'] === (int)$user['id']) {
            // A pending release cannot defeat a customer's right to dispute.
            $cancel = $pdo->prepare("UPDATE admin_dual_approvals SET status='REJECTED', decided_at=UTC_TIMESTAMP()
                WHERE service_request_id=? AND action_type='ESCROW_RELEASE' AND status='PENDING'");
            $cancel->execute([$requestId]);
            if ($cancel->rowCount()) {
                admin_audit(null,'RELEASE_SUPERSEDED_BY_DISPUTE','ESCROW',(string)$requestId,null,
                    ['customer_id'=>(int)$user['id']],'Müşteri itirazı açıldı.');
            }
        }
        if ($currentStatus === 'FUNDS_HELD_IN_POOL') {
            visit_guard($pdo, $req, $nextState);
        } elseif (admin_job_has_open_approval($pdo, $requestId)) {
            throw new VisitConflict('Finans onayı bekleniyor.');
        }
        $upd = $pdo->prepare(
            'UPDATE service_requests SET escrow_status = :next_status, updated_at = NOW() WHERE id = :id'
        );
        $upd->execute([':next_status' => $nextState, ':id' => $requestId]);

        if ($nextState === 'CUSTOMER_APPROVED_RELEASED') {
            // The held payment becomes payable to the pro (payout batches).
            $pdo->prepare("UPDATE escrow_transactions SET status = 'RELEASED_TO_MASTER' WHERE service_request_id = :id AND status = 'HELD'")
                ->execute([':id' => $requestId]);
            ledger_close_job($pdo,$requestId);
            // Releasing from a dispute ends it: the customer withdrew it.
            if ($currentStatus === 'DISPUTED') {
                $pdo->prepare("UPDATE dispute_cases SET status = 'RESOLVED_PRO', resolved_at = NOW(),
                        decision_note = 'Müşteri itirazı geri çekip ödemeyi onayladı.' WHERE service_request_id = :id AND status IN ('OPEN', 'PRO_REPLIED')")
                    ->execute([':id' => $requestId]);
            }
        }

        // The dispute case lives in the same transaction as the status flip.
        if ($nextState === 'DISPUTED') {
            $case = $pdo->prepare(
                'INSERT INTO dispute_cases (service_request_id, opened_by_user_id, reason_code, description, status, created_at)
                 VALUES (:request_id, :opened_by, :reason_code, :description, :status, NOW())'
            );
            $case->execute([
                ':request_id'  => $requestId,
                ':opened_by'   => $user['id'],
                ':reason_code' => trim((string)($payload['reasonCode'] ?? $payload['reason_code'] ?? '')),
                ':description' => mb_substr(trim((string)($payload['description'] ?? '')), 0, DISPUTE_TEXT_MAX),
                ':status'      => 'OPEN',
            ]);
        }

        $pdo->commit();
        log_security_audit('ESCROW_STATE_CHANGED', 'SERVICE_REQUEST', (string)$requestId, [
            'from' => $currentStatus,
            'to'   => $nextState,
        ]);

        // Tell the counter-party (start -> customer, approve/dispute -> pro); the actor is skipped.
        $event = match ($nextState) {
            'WORK_IN_PROGRESS'           => 'JOB_STARTED',
            'CUSTOMER_APPROVED_RELEASED' => 'JOB_APPROVED',
            'DISPUTED'                   => 'JOB_DISPUTED',
            default                      => null,
        };
        if ($event !== null) {
            $total      = (int)$req['agreed_amount_cents'];
            $recipients = $event === 'JOB_STARTED' ? [(int)$req['customer_id']] : [(int)($req['master_id'] ?? 0)];
            notify_marketplace($pdo, $recipients, (int)$user['id'], $event, [
                'jobTitle'     => (string)$req['title'],
                'jobCode'      => (string)$requestId,
                'proName'      => $user['role'] === 'MASTER' ? (string)($user['full_name'] ?? '') : '',
                'customerName' => $user['role'] === 'CUSTOMER' ? (string)($user['full_name'] ?? '') : '',
                'payoutKurus'  => job_ledger_split($pdo,$requestId,$total,$req['created_at'])['net_kurus'],
            ]);
        }

        json_response([
            'success'       => true,
            'request_id'    => $requestId,
            'escrow_status' => e($nextState),
        ]);
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        if ($ex instanceof VisitConflict || $ex instanceof DomainException) {
            json_response(['success' => false, 'message' => e($ex->getMessage())], $ex instanceof VisitConflict ? 409 : 403);
        }
        if ($ex instanceof PDOException) {
            json_response(['success' => false, 'message' => 'İş güncellenemedi.'], 500);
        }
        json_response(['success' => false, 'message' => e($ex->getMessage())], 403);
    }
}

if ($action === 'dispute_reply') {
    $user      = require_authenticated_user(['MASTER']);
    $requestId = (int)($payload['jobId'] ?? $payload['request_id'] ?? 0);
    $reply     = trim((string)($payload['reply'] ?? ''));
    if ($requestId <= 0) {
        json_response(['success' => false, 'message' => 'Geçersiz iş kimliği.'], 400);
    }
    $errors = dispute_reply_errors($reply);
    if ($errors !== []) {
        json_response(['success' => false, 'message' => e(reset($errors)), 'errors' => $errors], 400);
    }

    $pdo = db();
    $pdo->beginTransaction();
    try {
        $req = dispute_job_for($pdo, $user, $requestId, true);
        if ((int)($req['master_id'] ?? 0) !== (int)$user['id']) {
            log_security_audit('IDOR_DISPUTE_REPLY_BLOCKED', 'SERVICE_REQUEST', (string)$requestId);
            throw new RuntimeException('Yalnızca işe atanmış uzman itiraza yanıt verebilir.');
        }
        $lock = $pdo->prepare('SELECT id, status FROM dispute_cases WHERE service_request_id = :id LIMIT 1 FOR UPDATE');
        $lock->execute([':id' => $requestId]);
        $case = $lock->fetch();
        if (!$case) {
            throw new RuntimeException('Bu iş için açık itiraz yok.');
        }
        if (!dispute_can_reply((string)$case['status'])) {
            throw new RuntimeException('Bu itiraza zaten yanıt verildi.');
        }
        $upd = $pdo->prepare(
            "UPDATE dispute_cases SET pro_reply = :reply, replied_at = NOW(), status = 'PRO_REPLIED' WHERE id = :id"
        );
        $upd->execute([':reply' => mb_substr($reply, 0, DISPUTE_TEXT_MAX), ':id' => (int)$case['id']]);
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        json_response(['success' => false, 'message' => e($ex->getMessage())], 403);
    }

    log_security_audit('DISPUTE_PRO_REPLIED', 'SERVICE_REQUEST', (string)$requestId);
    notify_user(
        $pdo,
        (int)$req['customer_id'],
        'JOB_STATUS',
        'Uzman itiraza yanıt verdi',
        ((string)($user['full_name'] ?? '') ?: 'Uzman') . ' · ' . (string)$req['title'] . ' · Yanıtı itiraz detayında okuyabilirsin.',
        '/jobs/' . $requestId . '/dispute'
    );

    json_response(['success' => true, 'jobId' => $requestId, 'status' => 'PRO_REPLIED']);
}

json_response(['success' => false, 'message' => 'Bilinmeyen işlem komutu.'], 400);
