<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/escrow-jobs.php'; // DISPUTE_EVIDENCE_MAX
require_once __DIR__ . '/../includes/leads.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['success' => false, 'message' => 'Yalnızca POST metodu kabul edilir.'], 405);
}

require_valid_csrf();
$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);

$docCategory = strtoupper(trim((string)($_POST['doc_category'] ?? 'SITE_PHOTO')));
$requestId   = filter_input(INPUT_POST, 'service_request_id', FILTER_VALIDATE_INT) ?: null;
$leadId      = filter_input(INPUT_POST, 'lead_id', FILTER_VALIDATE_INT)
    ?: (filter_input(INPUT_POST, 'leadId', FILTER_VALIDATE_INT) ?: null);

// ID_CARD / CERTIFICATE: KYC documents the applicant attaches to me.php become_pro
// (includes/kyc.php KYC_DOC_CATEGORIES); they are not linked to a job or lead.
$validCategories = ['SITE_PHOTO', 'DAMAGE_REPORT', 'MEB_MYK_CERTIFICATE', 'LEAD_PHOTO', 'ID_CARD', 'CERTIFICATE'];
if (!in_array($docCategory, $validCategories, true)) {
    json_response(['success' => false, 'message' => 'Geçersiz belge kategorisi.'], 400);
}

$pdo      = db();
$maxBytes = 5_242_880;

// LEAD_PHOTO: 1-5 photos the owner attaches to an open lead (includes/leads.php limits).
if ($docCategory === 'LEAD_PHOTO') {
    if ($leadId === null || $leadId <= 0) {
        json_response(['success' => false, 'message' => 'Talep fotoğrafı için leadId gereklidir.'], 400);
    }
    $stmt = $pdo->prepare('SELECT id, owner_customer_id, state, expires_at, accepted_offer_id FROM leads WHERE id = :id LIMIT 1');
    $stmt->execute([':id' => $leadId]);
    $lead = $stmt->fetch();
    if (!$lead) {
        json_response(['success' => false, 'message' => 'Talep bulunamadı.'], 404);
    }
    if ((int)$lead['owner_customer_id'] !== (int)$user['id']) {
        log_security_audit('IDOR_DOCUMENT_UPLOAD_BLOCKED', 'LEAD', (string)$leadId);
        json_response(['success' => false, 'message' => 'Bu talebe fotoğraf yükleme yetkiniz yok.'], 403);
    }
    $nowUtc = new DateTimeImmutable('now', new DateTimeZone('UTC'));
    $state  = lead_effective_state($lead, $nowUtc);
    if ($state !== 'OPEN_FOR_OFFERS' && $state !== 'DRAFT') {
        json_response(['success' => false, 'errorCode' => 'LEAD_NOT_OPEN', 'message' => 'Kapanmış talebe fotoğraf eklenemez.'], 409);
    }
    $cnt = $pdo->prepare("SELECT COUNT(*) FROM uploaded_documents WHERE lead_id = :id AND doc_category = 'LEAD_PHOTO'");
    $cnt->execute([':id' => $leadId]);
    $existing = (int)$cnt->fetchColumn();
    $file     = is_array($_FILES['document'] ?? null) ? $_FILES['document'] : [];
    $err      = lead_photo_error($existing, (int)($file['size'] ?? 0), (string)($file['type'] ?? 'image/jpeg'));
    if ($err !== null) {
        json_response(['success' => false, 'errorCode' => $err['errorCode'], 'message' => $err['message']], $err['status']);
    }
    $maxBytes = lead_photo_limits()['maxBytes'];
} else {
    $leadId = null;
}

// Require job link upfront for dispute evidence before checking job ownership.
if ($docCategory === 'DAMAGE_REPORT' && ($requestId === null || $requestId <= 0)) {
    json_response(['success' => false, 'errorCode' => 'JOB_REQUIRED', 'message' => 'Kanıt bir işe bağlı olmalıdır.'], 400);
}

// Anti-IDOR check if linked to a specific service_request_id: either party of the
// job (customer or assigned pro) may attach DAMAGE_REPORT evidence for the dispute center.
if ($requestId !== null && $requestId > 0) {
    $stmt = $pdo->prepare('SELECT id, customer_id, master_id FROM service_requests WHERE id = :id LIMIT 1');
    $stmt->execute([':id' => $requestId]);
    $req = $stmt->fetch();

    $isAuthorized = $req && (
        (int)$req['customer_id'] === $user['id']
        || ((int)($req['master_id'] ?? 0) === $user['id'])
    );

    if (!$isAuthorized) {
        log_security_audit('IDOR_DOCUMENT_UPLOAD_BLOCKED', 'SERVICE_REQUEST', (string)$requestId);
        json_response(['success' => false, 'message' => 'Bu iş kaydına fotoğraf veya belge yükleme yetkiniz yok.'], 403);
    }
}

// Dispute evidence is capped per uploader (both sides get their own
// DISPUTE_EVIDENCE_MAX) and stops once the dispute is decided.
if ($docCategory === 'DAMAGE_REPORT') {
    $dc = $pdo->prepare('SELECT status FROM dispute_cases WHERE service_request_id = :id LIMIT 1');
    $dc->execute([':id' => $requestId]);
    $disputeStatus = (string)($dc->fetchColumn() ?: '');
    if ($disputeStatus !== '' && !in_array($disputeStatus, ['OPEN', 'PRO_REPLIED'], true)) {
        json_response(['success' => false, 'errorCode' => 'DISPUTE_CLOSED', 'message' => 'Karar verilmiş itiraza kanıt eklenemez.'], 409);
    }
    $mine = $pdo->prepare("SELECT COUNT(*) FROM uploaded_documents WHERE service_request_id = :id AND uploader_user_id = :u AND doc_category = 'DAMAGE_REPORT'");
    $mine->execute([':id' => $requestId, ':u' => $user['id']]);
    $limitErr = dispute_evidence_limit_error((int)$mine->fetchColumn());
    if ($limitErr !== null) {
        json_response(['success' => false, 'errorCode' => 'EVIDENCE_LIMIT', 'message' => $limitErr['message']], $limitErr['status']);
    }
}

if (empty($_FILES['document']) || !is_array($_FILES['document'])) {
    json_response(['success' => false, 'message' => 'Lütfen yüklenecek dosyayı seçiniz.'], 400);
}

try {
    // PDF only for certificates and id scans; site photos and damage reports strictly allow JPEG/PNG/WebP
    $allowPdf = in_array($docCategory, ['MEB_MYK_CERTIFICATE', 'CERTIFICATE', 'ID_CARD'], true);
    $verified = validate_uploaded_file_magic($_FILES['document'], $allowPdf, $maxBytes);

    if ($verified['mime'] !== 'application/pdf') {
        require_once __DIR__ . '/../includes/safe-image.php';
        $verified = sanitize_upload_image($_FILES['document']['tmp_name'], $verified, $maxBytes);
    }

    $uploadDir = dirname(__DIR__) . '/uploads/documents';
    if (!is_dir($uploadDir) && !mkdir($uploadDir, 0750, true) && !is_dir($uploadDir)) {
        throw new RuntimeException('Yükleme dizini oluşturulamadı.');
    }

    $destPath = $uploadDir . '/' . $verified['stored_filename'];
    if (!move_uploaded_file((string)$_FILES['document']['tmp_name'], $destPath)) {
        throw new RuntimeException('Dosya güvenli depolama alanına taşınamadı.');
    }

    // Limits are re-counted under a lock on the parent row: two uploads at
    // the same moment both passed the early count above.
    $pdo->beginTransaction();
    $overLimit = null;
    if ($docCategory === 'DAMAGE_REPORT') {
        $pdo->prepare('SELECT id FROM service_requests WHERE id = :id FOR UPDATE')->execute([':id' => $requestId]);
        $mine = $pdo->prepare("SELECT COUNT(*) FROM uploaded_documents WHERE service_request_id = :id AND uploader_user_id = :u AND doc_category = 'DAMAGE_REPORT'");
        $mine->execute([':id' => $requestId, ':u' => $user['id']]);
        $overLimit = dispute_evidence_limit_error((int)$mine->fetchColumn());
    } elseif ($leadId !== null) {
        $pdo->prepare('SELECT id FROM leads WHERE id = :id FOR UPDATE')->execute([':id' => $leadId]);
        $cnt = $pdo->prepare("SELECT COUNT(*) FROM uploaded_documents WHERE lead_id = :id AND doc_category = 'LEAD_PHOTO'");
        $cnt->execute([':id' => $leadId]);
        $overLimit = lead_photo_error((int)$cnt->fetchColumn(), (int)$verified['size'], (string)$verified['mime']);
    }
    if ($overLimit !== null) {
        $pdo->rollBack();
        @unlink($destPath);
        json_response(['success' => false, 'errorCode' => $overLimit['errorCode'], 'message' => $overLimit['message']], $overLimit['status']);
    }

    $ins = $pdo->prepare(
        'INSERT INTO uploaded_documents (uploader_user_id, service_request_id, lead_id, doc_category, stored_filename, detected_mime, file_size_bytes, sha256_checksum, created_at)
         VALUES (:user_id, :req_id, :lead_id, :category, :filename, :mime, :size, :sha256, NOW())'
    );
    $ins->execute([
        ':user_id'  => $user['id'],
        ':req_id'   => $requestId,
        ':lead_id'  => $leadId,
        ':category' => $docCategory,
        ':filename' => $verified['stored_filename'],
        ':mime'     => $verified['mime'],
        ':size'     => $verified['size'],
        ':sha256'   => $verified['sha256'],
    ]);
    // PDO MySQL can clear the connection's insert id on commit. Capture
    // this exact row now, but expose it only after a successful commit.
    $documentId = (int)$pdo->lastInsertId();
    if ($documentId <= 0) {
        throw new RuntimeException('Belge kaydı doğrulanamadı.');
    }
    $pdo->commit();
    $committed = true;

    json_response([
        'success'         => true,
        'id'              => $documentId,
        'stored_filename' => e($verified['stored_filename']),
        'url'             => $leadId !== null ? e((string)lead_photo_url($verified['stored_filename'])) : null,
        'detected_mime'   => e($verified['mime']),
        'sha256_checksum' => e($verified['sha256']),
        'message'         => 'Dosya Magic-Byte ve MIME doğrulamasından geçerek güvenle kaydedildi.',
    ], 201);
} catch (Throwable $ex) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    if (isset($destPath) && is_file($destPath) && !isset($committed)) {
        @unlink($destPath); // the row was never stored
    }
    log_security_audit('FILE_UPLOAD_REJECTED', 'DOCUMENT', $docCategory, ['exception_type' => get_debug_type($ex)]);
    json_response(['success' => false, 'message' => 'Belge yüklenemedi. Dosya türünü ve boyutunu kontrol edin.'], 400);
}
