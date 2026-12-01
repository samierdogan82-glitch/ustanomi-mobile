<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/notifications.php';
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
    if (!$isParty && $user['role'] !== 'ADMIN') {
        log_security_audit('IDOR_DISPUTE_BLOCKED', 'SERVICE_REQUEST', (string)$requestId);
        throw new RuntimeException('Bu işin itirazını görme yetkiniz yok.');
    }
    return $req;
}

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
    $evidence = [];
    foreach ($docs->fetchAll() as $d) {
        $evidence[] = [
            'id'             => (int)$d['id'],
            'uploaderUserId' => (int)$d['uploader_user_id'],
            'url'            => e($base . '/uploads/documents/' . (string)$d['stored_filename']),
            'mime'           => e((string)$d['detected_mime']),
            'createdAt'      => e((string)$d['created_at']),
        ];
    }

    $dec = $pdo->prepare(
        'SELECT final_decision, customer_refund_kurus, pro_payout_kurus, platform_fee_kurus, reason, created_at
         FROM escrow_dispute_decisions WHERE service_request_id = :id LIMIT 1'
    );
    $dec->execute([':id' => $requestId]);
    $decisionRow = $dec->fetch() ?: null;

    json_response([
        'success'      => true,
        'jobId'        => $requestId,
        'escrowStatus' => e((string)$req['escrow_status']),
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
        'evidence'     => $evidence,
        'decision'     => $decisionRow === null ? null : [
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
    $user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);

    if ($user['role'] === 'ADMIN') {
        $stmt = db()->prepare(
            'SELECT r.id, r.request_code, r.customer_id, r.master_id, r.category, r.city, r.district,
                    r.title, r.description, r.agreed_amount_cents, r.escrow_status, r.created_at
             FROM service_requests r
             ORDER BY r.created_at DESC
             LIMIT 100'
        );
        $stmt->execute();
    } elseif ($user['role'] === 'MASTER') {
        $stmt = db()->prepare(
            'SELECT r.id, r.request_code, r.customer_id, r.master_id, r.category, r.city, r.district,
                    r.title, r.description, r.agreed_amount_cents, r.escrow_status, r.created_at
             FROM service_requests r
             WHERE r.master_id = :master_id
             ORDER BY r.created_at DESC
             LIMIT 100'
        );
        $stmt->execute([':master_id' => $user['id']]);
    } else {
        $stmt = db()->prepare(
            'SELECT r.id, r.request_code, r.customer_id, r.master_id, r.category, r.city, r.district,
                    r.title, r.description, r.agreed_amount_cents, r.escrow_status, r.created_at
             FROM service_requests r
             WHERE r.customer_id = :customer_id
             ORDER BY r.created_at DESC
             LIMIT 100'
        );
        $stmt->execute([':customer_id' => $user['id']]);
    }

    $items = [];
    foreach ($stmt->fetchAll() as $row) {
        $items[] = [
            'id'                  => (int)$row['id'],
            'request_code'        => e((string)$row['request_code']),
            'customer_id'         => (int)$row['customer_id'],
            'master_id'           => $row['master_id'] !== null ? (int)$row['master_id'] : null,
            'category'            => e((string)$row['category']),
            'city'                => e((string)$row['city']),
            'district'            => e((string)$row['district']),
            'title'               => e((string)$row['title']),
            'description'         => e((string)$row['description']),
            'agreed_amount_cents' => (int)$row['agreed_amount_cents'],
            'escrow_status'       => e((string)$row['escrow_status']),
            'created_at'          => e((string)$row['created_at']),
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
    $user        = require_authenticated_user(['CUSTOMER', 'ADMIN']);
    $category    = trim((string)($payload['category'] ?? 'Tesisat & Tadilat'));
    $city        = trim((string)($payload['city'] ?? 'İstanbul'));
    $district    = trim((string)($payload['district'] ?? 'Kadıköy'));
    $title       = trim((string)($payload['title'] ?? ''));
    $description = trim((string)($payload['description'] ?? ''));
    $amountCents = max(0, (int)($payload['agreed_amount_cents'] ?? 0));

    if (mb_strlen($title) < 4 || mb_strlen($description) < 10) {
        json_response(['success' => false, 'message' => 'Lütfen iş başlığını ve detaylı açıklamayı giriniz.'], 400);
    }

    $requestCode = 'UST-' . date('Y') . '-' . random_int(100000, 999999);
    $stmt = db()->prepare(
        'INSERT INTO service_requests (request_code, customer_id, category, city, district, title, description, agreed_amount_cents, escrow_status, created_at)
         VALUES (:request_code, :customer_id, :category, :city, :district, :title, :description, :amount, :status, NOW())'
    );
    $stmt->execute([
        ':request_code' => $requestCode,
        ':customer_id'  => $user['id'],
        ':category'     => mb_substr($category, 0, 80),
        ':city'         => mb_substr($city, 0, 80),
        ':district'     => mb_substr($district, 0, 80),
        ':title'        => mb_substr($title, 0, 180),
        ':description'  => mb_substr($description, 0, 2500),
        ':amount'       => $amountCents,
        ':status'       => 'PENDING_PAYMENT',
    ]);

    $newId = (int)db()->lastInsertId();
    log_security_audit('SERVICE_REQUEST_CREATED', 'SERVICE_REQUEST', (string)$newId, ['request_code' => $requestCode]);

    json_response([
        'success'      => true,
        'id'           => $newId,
        'request_code' => e($requestCode),
    ], 201);
}

if ($action === 'transition_escrow') {
    $user      = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
    $requestId = (int)($payload['request_id'] ?? 0);
    $nextState = trim((string)($payload['next_status'] ?? ''));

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
    $pdo->beginTransaction();

    try {
        $stmt = $pdo->prepare(
            'SELECT id, customer_id, master_id, title, agreed_amount_cents, escrow_status
             FROM service_requests
             WHERE id = :id
             LIMIT 1
             FOR UPDATE'
        );
        $stmt->execute([':id' => $requestId]);
        $req = $stmt->fetch();

        if (!$req) {
            throw new RuntimeException('İş kaydı bulunamadı.');
        }

        $currentStatus = (string)$req['escrow_status'];
        if (!can_transition_escrow($currentStatus, $nextState)) {
            throw new RuntimeException('Geçersiz Güvenli Havuz durum geçişi.');
        }

        // Anti-IDOR & RBAC Ownership checks per transition
        if ($nextState === 'WORK_IN_PROGRESS') {
            $isOwnerMaster = $user['role'] === 'MASTER' && (int)($req['master_id'] ?? 0) === $user['id'];
            if (!$isOwnerMaster && $user['role'] !== 'ADMIN') {
                log_security_audit('IDOR_ESCROW_TRANSITION_BLOCKED', 'SERVICE_REQUEST', (string)$requestId, ['attempted_state' => $nextState]);
                throw new RuntimeException('Yalnızca işe atanmış doğrulanmış usta işi başlatabilir.');
            }
        }

        if (in_array($nextState, ['CUSTOMER_APPROVED_RELEASED', 'DISPUTED'], true)) {
            $isOwnerCustomer = $user['role'] === 'CUSTOMER' && (int)$req['customer_id'] === $user['id'];
            if (!$isOwnerCustomer && $user['role'] !== 'ADMIN') {
                log_security_audit('IDOR_ESCROW_RELEASE_BLOCKED', 'SERVICE_REQUEST', (string)$requestId, ['attempted_state' => $nextState]);
                throw new RuntimeException('Güvenli Havuz ödemesini yalnızca iş sahibi müşteri onaylayabilir.');
            }
        }

        $upd = $pdo->prepare(
            'UPDATE service_requests SET escrow_status = :next_status, updated_at = NOW() WHERE id = :id'
        );
        $upd->execute([':next_status' => $nextState, ':id' => $requestId]);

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
                // 88% pro share, same rounding as checkout.php.
                'payoutKurus'  => $total - (int)round(($total * 1200) / 10000),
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
            throw new RuntimeException('Yalnızca işe atanmış usta itiraza yanıt verebilir.');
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
        'Usta itiraza yanıt verdi',
        ((string)($user['full_name'] ?? '') ?: 'Usta') . ' · ' . (string)$req['title'] . ' · Yanıtı itiraz detayında okuyabilirsin.',
        '/jobs/' . $requestId . '/dispute'
    );

    json_response(['success' => true, 'jobId' => $requestId, 'status' => 'PRO_REPLIED']);
}

json_response(['success' => false, 'message' => 'Bilinmeyen işlem komutu.'], 400);
