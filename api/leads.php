<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/leads.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/social.php'; // is_blocked_between() for targeted leads

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$nowUtc = new DateTimeImmutable('now', new DateTimeZone('UTC'));
$nowSql = $nowUtc->format('Y-m-d H:i:s');

/** @param array<string,mixed> $row @param list<string> $photos @return array<string,mixed> */
function lead_json(array $row, array $photos, DateTimeImmutable $nowUtc): array
{
    $maskedPhone = '***' . substr((string)$row['phone'], -4);
    return lead_schedule_public($row) + [
        'leadId'                   => (int)$row['id'],
        'ownerCustomerId'          => (int)$row['owner_customer_id'],
        'serviceTitle'             => e(mask_phone_numbers((string)$row['service_title'])),
        'category'                 => e((string)$row['category']),
        'city'                     => e((string)$row['city']),
        'details'                  => e(mask_phone_numbers((string)$row['details'])),
        'urgency'                  => e((string)$row['urgency']),
        'contactPhoneMaskedOrFull' => e($maskedPhone),
        'state'                    => e(lead_effective_state($row, $nowUtc)),
        'acceptedOfferId'          => $row['accepted_offer_id'] !== null ? (int)$row['accepted_offer_id'] : null,
        'assignedProUserId'        => $row['assigned_pro_user_id'] !== null ? (int)$row['assigned_pro_user_id'] : null,
        'assignedJobId'            => $row['assigned_job_id'] !== null ? e((string)$row['assigned_job_id']) : null,
        'photos'                   => array_map('e', $photos),
        // Direct hire: the pro this lead was addressed to (null = open to everyone).
        'targetProUserId'          => ($row['target_pro_user_id'] ?? null) !== null ? (int)$row['target_pro_user_id'] : null,
        'targetProHandle'          => ($row['target_pro_handle'] ?? null) !== null && (string)$row['target_pro_handle'] !== ''
            ? e((string)$row['target_pro_handle']) : null,
        'sourceTalentPostId'       => ($row['source_talent_post_id'] ?? null) !== null ? (int)$row['source_talent_post_id'] : null,
        'createdAt'                => isset($row['created_at']) ? e((string)$row['created_at']) : null,
        'expiresAt'                => ($row['expires_at'] ?? null) !== null ? e((string)$row['expires_at']) : null,
        'cancelledAt'              => ($row['cancelled_at'] ?? null) !== null ? e((string)$row['cancelled_at']) : null,
        'isDemoEnvironment'        => false,
        'version'                  => (int)$row['version'],
        // Live offers (waiting or accepted): the customer's list shows progress.
        'offersCount'              => (int)($row['offers_count'] ?? 0),
    ];
}

/** @param list<int> $leadIds @return array<int,list<string>> */
function lead_photos_for(PDO $pdo, array $leadIds): array
{
    if ($leadIds === []) {
        return [];
    }
    $marks = implode(',', array_fill(0, count($leadIds), '?'));
    $stmt  = $pdo->prepare(
        "SELECT lead_id, stored_filename FROM uploaded_documents
         WHERE doc_category = 'LEAD_PHOTO' AND lead_id IN ($marks) ORDER BY id ASC"
    );
    $stmt->execute(array_values($leadIds));
    return lead_photo_map($stmt->fetchAll());
}

const LEAD_COLUMNS = 'id, owner_customer_id, phone, service_title, category, city, district, slot_start, slot_end, service_location, visit_kind, budget_kurus, details, urgency, state,
                      accepted_offer_id, assigned_pro_user_id, assigned_job_id, version, created_at, expires_at, cancelled_at,
                      target_pro_user_id, source_talent_post_id,
                      (SELECT psp.handle FROM pro_social_profiles psp WHERE psp.user_id = leads.target_pro_user_id LIMIT 1) AS target_pro_handle,
                      (SELECT COUNT(*) FROM pro_offers po WHERE po.lead_id = leads.id AND po.state IN ("PENDING", "ACCEPTED")) AS offers_count';

if ($method === 'GET') {
    $leadId   = isset($_GET['leadId']) ? (int)$_GET['leadId'] : 0;
    $status   = trim((string)($_GET['status'] ?? ''));
    $category = trim((string)($_GET['category'] ?? ''));
    $city     = trim((string)($_GET['city'] ?? ''));

    // Anti-IDOR: CUSTOMERS see only their own leads; verified MASTERS see OPEN_FOR_OFFERS or their assigned leads
    $sql    = 'SELECT ' . LEAD_COLUMNS . ' FROM leads WHERE 1=1';
    $params = [];

    // ?mine=1: the caller's own requests, whatever the role (a customer who
    // became a pro still owns, pays and approves the requests they opened).
    $mine = ($_GET['mine'] ?? '') === '1';
    if ($mine || $user['role'] === 'CUSTOMER') {
        expire_open_leads(db(), $nowSql, (int)$user['id']);
        $sql .= ' AND owner_customer_id = :owner_id';
        $params[':owner_id'] = $user['id'];
    } elseif ($user['role'] === 'MASTER') {
        if ((int)$user['is_verified_master'] !== 1) {
            json_response([
                'errorCode' => 'PRO_VERIFICATION_REQUIRED',
                'message'   => 'Açık hizmet taleplerini görüntülemek için doğrulanmış uzman hesabı gereklidir.',
            ], 403);
        }
        expire_open_leads(db(), $nowSql, null);
        // Targeted leads ("Teklif al" on a video) are shown only to their pro.
        $sql .= ' AND ' . lead_pro_visibility_sql(':pro_id', ':pro_id2');
        $params[':pro_id']  = $user['id'];
        $params[':pro_id2'] = $user['id'];
        $sql .= ' AND (assigned_pro_user_id = :mine_pro OR ' . LEAD_MATCH_SQL . ')';
        $params[':mine_pro'] = $params[':match_pro'] = $user['id'];
        if (isset($_GET['minBudgetKurus'])) {
            $min = filter_var($_GET['minBudgetKurus'], FILTER_VALIDATE_INT);
            if ($min === false || $min < 0) {
                json_response(['message' => 'Bütçe filtresi geçersiz.'], 400);
            }
            $sql .= ' AND budget_kurus >= :minimum';
            $params[':minimum'] = $min;
        }
    } else {
        expire_open_leads(db(), $nowSql, null);
    }

    if ($leadId > 0) {
        $sql .= ' AND id = :lead_id';
        $params[':lead_id'] = $leadId;
    }
    if ($status !== '') {
        $sql .= ' AND state = :state';
        $params[':state'] = $status;
    }
    if ($category !== '') {
        $sql .= ' AND ' . service_category_sql('leads.category') . ' = :category';
        $params[':category'] = service_category($category);
    }
    if ($city !== '') {
        $sql .= ' AND city = :city';
        $params[':city'] = $city;
    }

    if (isset($_GET['district']) && is_string($_GET['district']) && trim($_GET['district']) !== '') {
        $sql .= ' AND district = :area';
        $params[':area'] = trim($_GET['district']);
    }
    $sql .= ' ORDER BY created_at DESC LIMIT 100';
    $stmt = db()->prepare($sql);
    $stmt->execute($params);

    $rows   = $stmt->fetchAll();
    $photos = lead_photos_for(db(), array_map(static fn(array $r): int => (int)$r['id'], $rows));
    $leads  = [];
    foreach ($rows as $row) {
        $leads[] = lead_json($row, $photos[(int)$row['id']] ?? [], $nowUtc);
    }

    json_response([
        'status'     => 'ok',
        'viewerRole' => e((string)$user['role']),
        'leads'      => $leads,
    ]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);

$claimedRole = trim((string)($payload['claimedRole'] ?? ''));
if ($claimedRole !== '' && strtoupper($claimedRole) !== strtoupper((string)$user['role'])) {
    log_security_audit('ROLE_SPOOFING_REJECTED', 'LEAD', null, ['claimed' => $claimedRole, 'actual' => $user['role']]);
    json_response([
        'errorCode' => 'ROLE_SPOOFING_REJECTED',
        'message'   => 'İstemci rolü ile doğrulanmış oturum rolü uyuşmuyor.',
    ], 403);
}

$action = strtolower(trim((string)($payload['action'] ?? 'create')));

// ---------------------------------------------------------------------------
// action=cancel: the owner closes an open lead; pros with pending offers are told.
// ---------------------------------------------------------------------------
if ($action === 'cancel') {
    $leadId = (int)($payload['leadId'] ?? 0);
    if ($leadId <= 0) {
        json_response(['errorCode' => 'INVALID_LEAD_ID', 'message' => 'Geçerli bir leadId belirtilmelidir.'], 400);
    }

    $pdo  = db();
    $stmt = $pdo->prepare('SELECT ' . LEAD_COLUMNS . ' FROM leads WHERE id = :id LIMIT 1');
    $stmt->execute([':id' => $leadId]);
    $lead = $stmt->fetch();
    if (!$lead) {
        json_response(['errorCode' => 'LEAD_NOT_FOUND', 'message' => 'Talep bulunamadı.'], 404);
    }

    // ADMIN may cancel on the owner's behalf; everyone else must own the lead.
    $actingAs = $user['role'] === 'ADMIN' ? (int)$lead['owner_customer_id'] : (int)$user['id'];
    $err      = lead_cancel_error($lead, $actingAs, $nowUtc);
    if ($err !== null) {
        if ($err['status'] === 403) {
            log_security_audit('IDOR_LEAD_CANCEL_BLOCKED', 'LEAD', (string)$leadId);
        }
        json_response(['errorCode' => $err['errorCode'], 'message' => $err['message']], $err['status']);
    }

    $pdo->beginTransaction();
    try {
        $upd = $pdo->prepare(
            'UPDATE leads SET state = "CANCELLED", cancelled_at = :now, version = version + 1
             WHERE id = :id AND state IN ("OPEN_FOR_OFFERS", "DRAFT") AND accepted_offer_id IS NULL'
        );
        $upd->execute([':now' => $nowSql, ':id' => $leadId]);
        if ($upd->rowCount() !== 1) {
            $pdo->rollBack();
            json_response(['errorCode' => 'LEAD_NOT_OPEN', 'message' => 'Bu talep artık iptal edilemez.'], 409);
        }

        $pros = $pdo->prepare('SELECT DISTINCT pro_user_id FROM pro_offers WHERE lead_id = :id AND state = "PENDING"');
        $pros->execute([':id' => $leadId]);
        $proIds = array_map(static fn(array $r): int => (int)$r['pro_user_id'], $pros->fetchAll());

        $pdo->prepare('UPDATE pro_offers SET state = "REJECTED" WHERE lead_id = :id AND state = "PENDING"')
            ->execute([':id' => $leadId]);
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        json_response(['errorCode' => 'INTERNAL_ERROR', 'message' => 'Talep iptal edilemedi.'], 500);
    }

    log_security_audit('LEAD_CANCELLED', 'LEAD', (string)$leadId, ['pending_offers' => count($proIds)]);
    notify_marketplace($pdo, $proIds, (int)$user['id'], 'LEAD_CANCELLED', [
        'leadId'    => $leadId,
        'leadTitle' => (string)$lead['service_title'],
    ]);

    $lead['state']        = 'CANCELLED';
    $lead['cancelled_at'] = $nowSql;
    $lead['version']      = (int)$lead['version'] + 1;
    json_response([
        'status' => 'ok',
        'lead'   => lead_json($lead, lead_photos_for($pdo, [$leadId])[$leadId] ?? [], $nowUtc),
    ]);
}

// ---------------------------------------------------------------------------
// action=publish: the owner opens a DRAFT for offers (14-day clock starts now).
// ---------------------------------------------------------------------------
if ($action === 'publish') {
    $leadId = (int)($payload['leadId'] ?? 0);
    $pdo    = db();
    $stmt   = $pdo->prepare('SELECT ' . LEAD_COLUMNS . ' FROM leads WHERE id = :id LIMIT 1');
    $stmt->execute([':id' => $leadId]);
    $lead = $stmt->fetch();
    if (!$lead || (int)$lead['owner_customer_id'] !== (int)$user['id']) {
        json_response(['errorCode' => 'LEAD_NOT_FOUND', 'message' => 'Talep bulunamadı.'], 404);
    }
    if ((string)$lead['state'] !== 'DRAFT') {
        json_response(['errorCode' => 'LEAD_NOT_DRAFT', 'message' => 'Yalnız taslak talep yayınlanabilir.'], 409);
    }
    if (($lead['slot_start'] !== null && $lead['slot_start'] <= $nowSql)
        || ($lead['target_pro_user_id'] !== null && !lead_matches_pro($pdo, $leadId, (int)$lead['target_pro_user_id']))) {
        json_response(['errorCode' => 'SLOT_UNAVAILABLE', 'message' => 'Talebin bölgesini ve randevu saatini kontrol edin.'], 409);
    }
    $expiresAt = min(lead_expires_at($nowUtc), $lead['slot_start'] ?? '9999-12-31');
    $pdo->prepare('UPDATE leads SET state = "OPEN_FOR_OFFERS", expires_at = :exp, version = version + 1 WHERE id = :id AND state = "DRAFT"')
        ->execute([':exp' => $expiresAt, ':id' => $leadId]);
    log_security_audit('LEAD_PUBLISHED', 'LEAD', (string)$leadId);
    if (($lead['target_pro_user_id'] ?? null) !== null) {
        notify_marketplace($pdo, [(int)$lead['target_pro_user_id']], (int)$user['id'], 'NEW_LEAD_FOR_YOU', [
            'leadId' => $leadId, 'leadTitle' => (string)$lead['service_title'], 'customerName' => (string)($user['full_name'] ?? ''),
        ]);
    }
    $lead['state']      = 'OPEN_FOR_OFFERS';
    $lead['expires_at'] = $expiresAt;
    $lead['version']    = (int)$lead['version'] + 1;
    json_response(['status' => 'ok', 'lead' => lead_json($lead, lead_photos_for($pdo, [$leadId])[$leadId] ?? [], $nowUtc)]);
}

if ($action !== 'create') {
    json_response(['errorCode' => 'UNKNOWN_ACTION', 'message' => 'Bilinmeyen işlem.'], 400);
}

// ---------------------------------------------------------------------------
// Create
// ---------------------------------------------------------------------------
// Any account may ask for work (a pro has a home too); a pro simply cannot
// bid on their own lead (pro_offers.php SELF_BIDDING_FORBIDDEN).

// Retry / double tap: the same request id returns the lead already made.
$clientRequestId = trim((string)($payload['clientRequestId'] ?? ''));
if ($clientRequestId !== '' && preg_match('/^[A-Za-z0-9_-]{8,64}$/', $clientRequestId) !== 1) {
    json_response(['errorCode' => 'VALIDATION_ERROR', 'message' => 'Geçersiz istek kimliği.'], 400);
}
/** Answers with the lead this request id already made; returns when there is none. */
$replyDuplicate = static function () use ($clientRequestId, $user, $nowUtc): void {
    $same = db()->prepare('SELECT ' . LEAD_COLUMNS . ' FROM leads WHERE owner_customer_id = :o AND client_request_id = :r LIMIT 1');
    $same->execute([':o' => $user['id'], ':r' => $clientRequestId]);
    if ($sameLead = $same->fetch()) {
        json_response(['status' => 'ok', 'duplicate' => true,
            'lead' => lead_json($sameLead, lead_photos_for(db(), [(int)$sameLead['id']])[(int)$sameLead['id']] ?? [], $nowUtc)]);
    }
};
if ($clientRequestId !== '') {
    $replyDuplicate();
}

$serviceTitle = mask_phone_numbers(trim((string)($payload['serviceTitle'] ?? '')));
$category     = mask_phone_numbers(trim((string)($payload['category'] ?? 'Tadilat & Dekorasyon')));
$city         = mask_phone_numbers(trim((string)($payload['city'] ?? 'Konya')));
$details      = mask_phone_numbers(trim((string)($payload['details'] ?? '')));
$urgency      = mask_phone_numbers(trim((string)($payload['urgency'] ?? 'Bu Hafta İçinde')));
$publishNow   = (bool)($payload['publishImmediately'] ?? true);
$initialState = $publishNow ? 'OPEN_FOR_OFFERS' : 'DRAFT';
$expiresAt    = lead_expires_at($nowUtc);

if (mb_strlen($serviceTitle) < 4 || mb_strlen($details) < 10) {
    json_response([
        'errorCode' => 'VALIDATION_ERROR',
        'message'   => 'Lütfen iş başlığını (en az 4 karakter) ve detayları (en az 10 karakter) giriniz.',
    ], 400);
}

try {
    $schedule = lead_schedule_input($payload, $nowUtc->getTimestamp());
} catch (InvalidArgumentException $ex) {
    json_response(['errorCode' => 'INVALID_SCHEDULE', 'message' => $ex->getMessage()], 400);
}
$expiresAt = min($expiresAt, $schedule['slot_start']);

// Direct hire: optional target pro (+ the video that started it).
$target = lead_target_payload($payload);
if ($target['error'] !== null) {
    json_response(['errorCode' => $target['error']['errorCode'], 'message' => $target['error']['message']], $target['error']['status']);
}
$targetProId     = $target['proUserId'];
$targetPostId    = $target['postId'];
$targetProHandle = null;
if ($targetProId !== null) {
    $proStmt = db()->prepare(
        'SELECT u.id, u.role, u.is_verified_master, u.is_active, u.is_suspended, u.deleted_at,
                (SELECT psp.handle FROM pro_social_profiles psp WHERE psp.user_id = u.id LIMIT 1) AS handle
         FROM users u WHERE u.id = :id LIMIT 1'
    );
    $proStmt->execute([':id' => $targetProId]);
    $proRow = $proStmt->fetch();
    $err    = lead_target_error($proRow, (int)$user['id'], is_blocked_between(db(), (int)$user['id'], $targetProId));
    if ($err !== null) {
        if ($err['errorCode'] === 'TARGET_BLOCKED') {
            log_security_audit('LEAD_TARGET_BLOCKED', 'LEAD', null, ['target' => $targetProId]);
        }
        json_response(['errorCode' => $err['errorCode'], 'message' => $err['message']], $err['status']);
    }
    $targetProHandle = ($proRow['handle'] ?? null) !== null && (string)$proRow['handle'] !== '' ? (string)$proRow['handle'] : null;
    if ($targetPostId !== null) {
        // The video must belong to the target; otherwise forget the source, keep the target.
        $postStmt = db()->prepare('SELECT 1 FROM talent_posts WHERE id = :id AND author_user_id = :pro AND deleted_at IS NULL LIMIT 1');
        $postStmt->execute([':id' => $targetPostId, ':pro' => $targetProId]);
        if (!$postStmt->fetchColumn()) {
            $targetPostId = null;
        }
    }
}

$stmt = db()->prepare(
    'INSERT INTO leads (owner_customer_id, phone, service_title, category, city, details, urgency, verified, state, created_at, expires_at,
                        target_pro_user_id, source_talent_post_id, client_request_id, district, slot_start, slot_end, service_location, visit_kind, budget_kurus)
     VALUES (:owner_id, :phone, :title, :category, :city, :details, :urgency, 1, :state, :now, :expires_at, :target_pro, :source_post, :req, :district, :slot_start, :slot_end, :location, :kind, :budget)'
);
$insert = [
    ':district'    => $schedule['district'],
    ':slot_start'  => $schedule['slot_start'],
    ':slot_end'    => $schedule['slot_end'],
    ':location' => $schedule['service_location'], ':kind' => $schedule['visit_kind'],
    ':budget'      => $schedule['budget_kurus'],
    ':req'         => $clientRequestId === '' ? null : $clientRequestId,
    ':owner_id'    => $user['id'],
    ':phone'       => '+905*********',
    ':title'       => mb_substr($serviceTitle, 0, 180),
    ':category'    => mb_substr($category, 0, 80),
    ':city'        => mb_substr($city, 0, 80),
    ':details'     => mb_substr($details, 0, 2500),
    ':urgency'     => mb_substr($urgency, 0, 80),
    ':state'       => $initialState,
    ':now'         => $nowSql,
    ':expires_at'  => $expiresAt,
    ':target_pro'  => $targetProId,
    ':source_post' => $targetPostId,
];
$pdo = db();
$pdo->beginTransaction();
try {
    $stmt->execute($insert);
    $leadId = (int)$pdo->lastInsertId();
    if ($targetProId !== null && !lead_matches_pro($pdo, $leadId, $targetProId)) {
        $pdo->rollBack();
        json_response(['errorCode' => 'SLOT_UNAVAILABLE',
            'message' => 'Ustanın mesleği, hizmet bölgesi, çalışma şekli veya saati bu talebe uygun değil.'], 409);
    }
    if ($schedule['private_address'] !== null) {
        $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?,?)')
            ->execute([$leadId, $schedule['private_address']]);
    }
    $pdo->commit();
} catch (PDOException $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    // Two taps raced past the check above: the unique (owner, request id)
    // key stopped the second insert, so answer with the first one's lead.
    if ($clientRequestId !== '' && $e->getCode() === '23000') {
        $replyDuplicate();
    }
    throw $e;
}

log_security_audit('LEAD_CREATED', 'LEAD', (string)$leadId, [
    'state'      => $initialState,
    'target_pro' => $targetProId,
    'source'     => $targetPostId,
]);

if ($targetProId !== null && $initialState === 'OPEN_FOR_OFFERS') {
    notify_marketplace(db(), [$targetProId], (int)$user['id'], 'NEW_LEAD_FOR_YOU', [
        'leadId'       => $leadId,
        'leadTitle'    => $serviceTitle,
        'customerName' => (string)($user['full_name'] ?? ''),
        'city'         => $city,
    ]);
}

json_response([
    'status' => 'ok',
    'lead'   => lead_schedule_public($schedule) + [
        'leadId'                   => $leadId,
        'ownerCustomerId'          => (int)$user['id'],
        'serviceTitle'             => e($serviceTitle),
        'category'                 => e($category),
        'city'                     => e($city),
        'details'                  => e($details),
        'urgency'                  => e($urgency),
        'contactPhoneMaskedOrFull' => '+905*********',
        'state'                    => $initialState,
        'acceptedOfferId'          => null,
        'assignedProUserId'        => null,
        'assignedJobId'            => null,
        'photos'                   => [],
        'targetProUserId'          => $targetProId,
        'targetProHandle'          => $targetProHandle !== null ? e($targetProHandle) : null,
        'sourceTalentPostId'       => $targetPostId,
        'createdAt'                => $nowSql,
        'expiresAt'                => $expiresAt,
        'cancelledAt'              => null,
        'isDemoEnvironment'        => false,
        'version'                  => 1,
    ],
], 201);
