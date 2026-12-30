<?php
declare(strict_types=1);

/**
 * Private media, access-checked on every request (session cookie):
 *   GET ?doc=<stored name>  lead photo (whoever may see the lead) or dispute
 *                           evidence (the job's customer / pro)
 *   GET ?dm=<stored name>   chat photo (the two people in that chat)
 * KYC documents are never served here (admin: api/admin/kyc.php). The
 * folders themselves are denied on the web (.htaccess). Same 404 for every
 * "no"; a block between the two users also hides chat photos.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/media-stream.php';
require_once __DIR__ . '/../includes/leads.php';
require_once __DIR__ . '/../includes/messaging.php';
require_once __DIR__ . '/../includes/social.php';

init_secure_session();
$viewer = (int)($_SESSION['user_id'] ?? 0);
if ($viewer <= 0) {
    media_not_found();
}
$pdo = db();
$roleQ = $pdo->prepare('SELECT role FROM users WHERE id = :id AND is_active = 1');
$roleQ->execute([':id' => $viewer]);
$role = (string)($roleQ->fetchColumn() ?: '');
if ($role === '') {
    media_not_found();
}

$doc = (string)($_GET['doc'] ?? '');
$dm  = (string)($_GET['dm'] ?? '');

if ($doc !== '') {
    if (preg_match('/^[a-f0-9]{32}\.(jpg|png|webp|pdf)$/', $doc) !== 1) {
        media_not_found();
    }
    $q = $pdo->prepare('SELECT doc_category, stored_filename, detected_mime, lead_id, service_request_id
        FROM uploaded_documents WHERE stored_filename = :f LIMIT 1');
    $q->execute([':f' => $doc]);
    $row = $q->fetch();
    if (!$row) {
        media_not_found();
    }
    $lead = null;
    $job = null;
    if ($row['doc_category'] === 'LEAD_PHOTO' && $row['lead_id'] !== null) {
        $l = $pdo->prepare('SELECT owner_customer_id, assigned_pro_user_id, target_pro_user_id, state FROM leads WHERE id = :id');
        $l->execute([':id' => (int)$row['lead_id']]);
        $lead = $l->fetch() ?: null;
        if ($lead && $role === 'MASTER' && $viewer !== (int)$lead['owner_customer_id']
            && $viewer !== (int)$lead['assigned_pro_user_id']
            && !lead_matches_pro($pdo, (int)$row['lead_id'], $viewer)) {
            media_not_found();
        }
    }
    if ($row['doc_category'] === 'DAMAGE_REPORT' && $row['service_request_id'] !== null) {
        $j = $pdo->prepare('SELECT customer_id, master_id FROM service_requests WHERE id = :id');
        $j->execute([':id' => (int)$row['service_request_id']]);
        $job = $j->fetch() ?: null;
    }
    if (!document_media_allowed($row, $lead, $job, $viewer, $role)) {
        media_not_found();
    }
    media_stream_file(dirname(__DIR__) . '/uploads/documents/' . $doc, (string)$row['detected_mime']);
}

if ($dm !== '') {
    if (preg_match('/^[a-f0-9]{32}\.jpg$/', $dm) !== 1) {
        media_not_found();
    }
    $q = $pdo->prepare('SELECT sender_user_id, recipient_user_id FROM dm_messages WHERE media_filename = :f LIMIT 1');
    $q->execute([':f' => $dm]);
    $row = $q->fetch();
    if (!$row) {
        media_not_found();
    }
    $a = (int)$row['sender_user_id'];
    $b = (int)$row['recipient_user_id'];
    if (($viewer !== $a && $viewer !== $b) || is_blocked_between($pdo, $a, $b)) {
        media_not_found();
    }
    media_stream_file(dirname(__DIR__) . '/uploads/' . USTANOMI_DM_MEDIA_DIR . '/' . $dm, 'image/jpeg');
}

media_not_found();
