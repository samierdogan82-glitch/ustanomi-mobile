<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/leads.php';
require_once __DIR__ . '/../includes/payout.php';
require_once __DIR__ . '/../includes/service-warranty.php';
require_once __DIR__ . '/../includes/offer-versions.php';

/**
 * What a customer weighs when comparing offers: the pro's handle, rating,
 * verification and finished jobs. Correlated subqueries on the offer's pro.
 */
const OFFER_PRO_TRUST_COLUMNS = '(SELECT psp.handle FROM pro_social_profiles psp WHERE psp.user_id = o.pro_user_id LIMIT 1) AS pro_handle,
                    (SELECT psp.rating_avg FROM pro_social_profiles psp WHERE psp.user_id = o.pro_user_id LIMIT 1) AS pro_rating,
                    (SELECT psp.rating_count FROM pro_social_profiles psp WHERE psp.user_id = o.pro_user_id LIMIT 1) AS pro_rating_count,
                    (SELECT u.is_verified_master FROM users u WHERE u.id = o.pro_user_id) AS pro_verified,
                    (SELECT COUNT(*) FROM service_requests sr WHERE sr.master_id = o.pro_user_id
                        AND sr.escrow_status = "CUSTOMER_APPROVED_RELEASED") AS pro_completed_jobs';

/** @return array<string, mixed> */
function offer_pro_trust(array $row): array
{
    $handle = isset($row['pro_handle']) && $row['pro_handle'] !== null && (string)$row['pro_handle'] !== '' ? (string)$row['pro_handle'] : null;
    return [
        'proHandle'        => $handle === null ? null : e($handle),
        'proRating'        => isset($row['pro_rating']) && $row['pro_rating'] !== null ? round((float)$row['pro_rating'], 2) : null,
        'proRatingCount'   => (int)($row['pro_rating_count'] ?? 0),
        'proVerified'      => (int)($row['pro_verified'] ?? 0) === 1,
        'proCompletedJobs' => (int)($row['pro_completed_jobs'] ?? 0),
    ];
}

/** Smallest offer accepted (10 TL), mirrored in OfferDraft.validate(). */
const PRO_OFFER_MIN_KURUS = 1000;

init_secure_session();
$nowUtc = new DateTimeImmutable('now', new DateTimeZone('UTC'));
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);

// ?mine=1 (pro): every offer this pro made, newest first, with the lead it
// belongs to — the "Tekliflerim" tab.
if ($method === 'GET' && ($_GET['mine'] ?? '') === '1') {
    if ($user['role'] !== 'MASTER') {
        json_response(['errorCode' => 'ROLE_FORBIDDEN', 'message' => 'Yalnızca uzmanlar tekliflerini listeleyebilir.'], 403);
    }
    expire_open_leads(db(), $nowUtc->format('Y-m-d H:i:s'), null);
    $stmt = db()->prepare(
        'SELECT o.id, o.lead_id, o.pro_user_id, o.sub_merchant_id, o.pro_display_name, o.category,
                o.price_kurus, o.estimated_duration, o.warranty_label, o.proposal_note, o.state, o.created_at,
                l.service_title, l.state AS lead_state, l.expires_at
         FROM pro_offers o JOIN leads l ON l.id = o.lead_id
         WHERE o.pro_user_id = :pro_id
         ORDER BY o.created_at DESC, o.id DESC
         LIMIT 100'
    );
    $stmt->execute([':pro_id' => $user['id']]);
    $offers = [];
    foreach ($stmt->fetchAll() as $row) {
        $offers[] = [
            'offerId'           => (int)$row['id'],
            'leadId'            => (int)$row['lead_id'],
            'proUserId'         => (int)$row['pro_user_id'],
            'subMerchantId'     => e((string)$row['sub_merchant_id']),
            'proDisplayName'    => e((string)$row['pro_display_name']),
            'category'          => e((string)$row['category']),
            'priceTl'           => round(((int)$row['price_kurus']) / 100, 2),
            'estimatedDuration' => offer_has_warranty_claim((string)$row['estimated_duration']) ? '' : e(mask_phone_numbers((string)$row['estimated_duration'])),
            'warrantyLabel'     => offer_warranty_label($row) ?? 'Teklif yenilenmeli',
            'proposalNote'      => offer_has_warranty_claim((string)$row['proposal_note']) ? '' : e(mask_phone_numbers((string)$row['proposal_note'])),
            'state'             => e((string)$row['state']),
            'createdAt'         => (string)$row['created_at'],
            'leadTitle'         => e(mask_phone_numbers((string)$row['service_title'])),
            'leadState'         => e(lead_effective_state(['state' => $row['lead_state'], 'expires_at' => $row['expires_at']], $nowUtc)),
        ];
    }
    json_response(['status' => 'ok', 'offers' => quote_attach(db(), $offers)]);
}

if ($method === 'GET') {
    $leadId = isset($_GET['leadId']) ? (int)$_GET['leadId'] : 0;
    if ($leadId <= 0) {
        json_response(['errorCode' => 'INVALID_LEAD_ID', 'message' => 'Geçerli bir leadId belirtilmelidir.'], 400);
    }

    $leadStmt = db()->prepare('SELECT id, owner_customer_id, service_title, state, expires_at, assigned_pro_user_id, target_pro_user_id FROM leads WHERE id = :id LIMIT 1');
    $leadStmt->execute([':id' => $leadId]);
    $lead = $leadStmt->fetch();

    if (!$lead) {
        json_response(['errorCode' => 'LEAD_NOT_FOUND', 'message' => 'İlgili hizmet talebi bulunamadı.'], 404);
    }

    // Anti-IDOR check
    if ($user['role'] === 'CUSTOMER' && (int)$lead['owner_customer_id'] !== (int)$user['id']) {
        json_response(['errorCode' => 'OWNERSHIP_FORBIDDEN', 'message' => 'Başka bir müşterinin tekliflerini görüntüleyemezsiniz.'], 403);
    }

    if ($user['role'] === 'MASTER' && (int)$lead['owner_customer_id'] !== (int)$user['id']) {
        if ((int)$lead['assigned_pro_user_id'] !== (int)$user['id']
            && !lead_matches_pro(db(), $leadId, (int)$user['id'])) {
            json_response(['errorCode' => 'LEAD_NOT_FOUND', 'message' => 'Talep bulunamadı.'], 404);
        }
        expire_open_leads(db(), $nowUtc->format('Y-m-d H:i:s'), null);
        $stmt = db()->prepare(
            'SELECT o.id, o.lead_id, o.pro_user_id, o.sub_merchant_id, o.pro_display_name, o.category,
                    o.price_kurus, o.estimated_duration, o.warranty_label, o.proposal_note, o.state,
                    ' . OFFER_PRO_TRUST_COLUMNS . '
             FROM pro_offers o
             WHERE o.lead_id = :lead_id AND o.pro_user_id = :pro_id
             ORDER BY o.created_at DESC'
        );
        $stmt->execute([':lead_id' => $leadId, ':pro_id' => $user['id']]);
    } else {
        $stmt = db()->prepare(
            'SELECT o.id, o.lead_id, o.pro_user_id, o.sub_merchant_id, o.pro_display_name, o.category,
                    o.price_kurus, o.estimated_duration, o.warranty_label, o.proposal_note, o.state,
                    ' . OFFER_PRO_TRUST_COLUMNS . '
             FROM pro_offers o
             WHERE o.lead_id = :lead_id
             ORDER BY o.price_kurus ASC'
        );
        $stmt->execute([':lead_id' => $leadId]);
    }

    $leadState = lead_effective_state($lead, $nowUtc);
    $offers = [];
    foreach ($stmt->fetchAll() as $row) {
        $offers[] = [
            'offerId'           => (int)$row['id'],
            'leadId'            => (int)$row['lead_id'],
            'proUserId'         => (int)$row['pro_user_id'],
            'subMerchantId'     => e((string)$row['sub_merchant_id']),
            'proDisplayName'    => e((string)$row['pro_display_name']),
            'category'          => e((string)$row['category']),
            'priceTl'           => round(((int)$row['price_kurus']) / 100, 2),
            'estimatedDuration' => offer_has_warranty_claim((string)$row['estimated_duration']) ? '' : e(mask_phone_numbers((string)$row['estimated_duration'])),
            'warrantyLabel'     => offer_warranty_label($row) ?? 'Teklif yenilenmeli',
            'proposalNote'      => offer_has_warranty_claim((string)$row['proposal_note']) ? '' : e(mask_phone_numbers((string)$row['proposal_note'])),
            'state'             => e((string)$row['state']),
            'leadTitle'         => e(mask_phone_numbers((string)$lead['service_title'])),
            'leadState'         => e($leadState),
        ] + offer_pro_trust($row);
    }

    json_response([
        'status'    => 'ok',
        'leadId'    => $leadId,
        'leadState' => e($leadState),
        'offers'    => quote_attach(db(), $offers),
    ]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_waf_rate_limit('pro_offer_write', 30, 600);

$claimedRole = trim((string)($payload['claimedRole'] ?? ''));
if ($claimedRole !== '' && strtoupper($claimedRole) !== strtoupper((string)$user['role'])) {
    json_response(['errorCode' => 'ROLE_SPOOFING_REJECTED', 'message' => 'Rol uyuşmazlığı tespit edildi.'], 403);
}

if ($user['role'] !== 'MASTER' || (int)$user['is_verified_master'] !== 1) {
    json_response([
        'errorCode' => 'PRO_VERIFICATION_REQUIRED',
        'message'   => 'Yalnızca MEB/MYK belgeli doğrulanmış uzmanlar teklif verebilir.',
    ], 403);
}

// action=withdraw: the pro takes back a pending offer (then may bid again).
if (($payload['action'] ?? '') === 'withdraw') {
    $offerId = (int)($payload['offerId'] ?? 0);
    $pdo = db();
    $q = $pdo->prepare('SELECT id, lead_id, pro_user_id, state FROM pro_offers WHERE id = :id LIMIT 1');
    $q->execute([':id' => $offerId]);
    $offer = $q->fetch();
    // Same answer for missing and not mine.
    if (!$offer || (int)$offer['pro_user_id'] !== (int)$user['id']) {
        json_response(['errorCode' => 'OFFER_NOT_FOUND', 'message' => 'Teklif bulunamadı.'], 404);
    }
    if ($offer['state'] !== 'PENDING') {
        json_response(['errorCode' => 'OFFER_NOT_PENDING', 'message' => 'Yalnız bekleyen teklif geri çekilebilir.'], 409);
    }
    $pdo->prepare('UPDATE pro_offers SET state = "WITHDRAWN" WHERE id = :id AND pro_user_id = :me AND state = "PENDING"')
        ->execute([':id' => $offerId, ':me' => $user['id']]);
    log_security_audit('PRO_OFFER_WITHDRAWN', 'PRO_OFFER', (string)$offerId, ['lead_id' => (int)$offer['lead_id']]);
    json_response(['status' => 'ok', 'offerId' => $offerId, 'state' => 'WITHDRAWN']);
}

// Bidding needs a saved payout profile (IBAN, unvan, TCKN/VKN): the escrow
// release has nowhere to go otherwise. The app opens /profile/payout on this code.
$payoutStmt = db()->prepare('SELECT user_id, provider, sub_merchant_key, status, provider_acceptance_ref, provider_accepted_at, transfer_method FROM pro_payout_profiles WHERE user_id = :id LIMIT 1');
$payoutStmt->execute([':id' => $user['id']]);
$payoutRow = $payoutStmt->fetch() ?: null;
if (!payout_eligible($payoutRow)) {
    json_response([
        'errorCode' => 'PAYOUT_PROFILE_REQUIRED',
        'message'   => payout_ready($payoutRow) ? 'Ödeme kuruluşunun hesap onayı bekleniyor.' : 'Teklif vermek için önce ödeme bilgilerinizi (IBAN, unvan, TCKN/VKN) girin.',
    ], 409);
}

$leadId            = (int)($payload['leadId'] ?? 0);
try {
    $quote = quote_input($payload);
} catch (InvalidArgumentException $ex) {
    json_response(['errorCode'=>'INVALID_QUOTE','message'=>$ex->getMessage()],400);
}
$priceKurus = $quote['totalKurus'];
$priceTl = $priceKurus / 100;
if (array_key_exists('priceTl', $payload) && (!is_numeric($payload['priceTl']) || (float)$payload['priceTl'] !== (float)$priceTl)) {
    json_response(['message'=>'Teklif tutarı kalemlerle eşleşmiyor.'],400);
}
$estimatedDuration = mask_phone_numbers(trim((string)($payload['estimatedDuration'] ?? '1-2 İş Günü')));
$warrantyLabel     = warranty_input(array_key_exists('warrantyLabel', $payload) ? $payload['warrantyLabel'] : '');
$proposalNote      = mask_phone_numbers(trim((string)($payload['proposalNote'] ?? '')));

if ($warrantyLabel === null || offer_has_warranty_claim($estimatedDuration . ' ' . $proposalNote)) {
    json_response(['errorCode' => 'INVALID_WARRANTY',
        'message' => 'Garanti koşullarını yalnızca ek garanti alanından seçin.'], 400);
}

if ($leadId <= 0 || $priceKurus <= 0 || mb_strlen($proposalNote) < 5) {
    json_response(['errorCode' => 'VALIDATION_ERROR', 'message' => 'Geçerli bir fiyat ve teklif açıklaması giriniz.'], 400);
}
// Kuruş fits a BIGINT; a float that large has already lost precision anyway.
if (!is_finite($priceTl) || $priceTl > 10_000_000) {
    json_response(['errorCode' => 'VALIDATION_ERROR', 'message' => 'Teklif tutarı en fazla 10.000.000 TL olabilir.'], 400);
}
// A floor keeps the commission and the provider's minimum charge meaningful.
if ($priceKurus < PRO_OFFER_MIN_KURUS) {
    json_response(['errorCode' => 'VALIDATION_ERROR', 'message' => 'Teklif tutarı en az 10 TL olmalı.'], 400);
}

// The lead row is locked for the whole check + insert so an acceptance that
// runs at the same moment (checkout.php locks the same row) cannot leave this
// offer PENDING forever on an already-assigned lead.
$pdo = db();
$pdo->beginTransaction();
$leadStmt = $pdo->prepare('SELECT id, owner_customer_id, category, service_title, state, expires_at, target_pro_user_id FROM leads WHERE id = :id LIMIT 1 FOR UPDATE');
$leadStmt->execute([':id' => $leadId]);
$lead = $leadStmt->fetch();

if (!$lead) {
    json_response(['errorCode' => 'LEAD_NOT_FOUND', 'message' => 'Talep bulunamadı.'], 404);
}
if ((int)$lead['owner_customer_id'] === (int)$user['id']) {
    json_response(['errorCode' => 'SELF_BIDDING_FORBIDDEN', 'message' => 'Kendi açtığınız talebe teklif veremezsiniz.'], 403);
}
// Direct hire: a lead addressed to one pro takes offers from that pro only.
if (($lead['target_pro_user_id'] ?? null) !== null && (int)$lead['target_pro_user_id'] !== (int)$user['id']) {
    log_security_audit('IDOR_TARGETED_LEAD_BID_BLOCKED', 'LEAD', (string)$leadId);
    json_response(['errorCode' => 'LEAD_TARGETED_TO_OTHER_PRO', 'message' => 'Bu talep başka bir uzmana özel; teklif veremezsiniz.'], 403);
}
if (!lead_matches_pro($pdo, $leadId, (int)$user['id'])) {
    $pdo->rollBack();
    json_response(['errorCode' => 'SLOT_UNAVAILABLE', 'message' => 'İlçe veya saat aralığı uygun değil.'], 409);
}
if (lead_is_expired($lead, $nowUtc)) {
    // No cron: the first pro to bid after the deadline writes EXPIRED back.
    $pdo->prepare('UPDATE leads SET state = "EXPIRED", version = version + 1 WHERE id = :id AND state = "OPEN_FOR_OFFERS"')
        ->execute([':id' => $leadId]);
    $pdo->commit();
    json_response([
        'errorCode'    => 'LEAD_EXPIRED',
        'currentState' => 'EXPIRED',
        'message'      => 'Bu talebin süresi doldu; yeni teklif alınmıyor.',
    ], 409);
}
if ((string)$lead['state'] !== 'OPEN_FOR_OFFERS') {
    $state = (string)$lead['state'];
    json_response([
        'errorCode'    => $state === 'CANCELLED' ? 'LEAD_CANCELLED' : ($state === 'EXPIRED' ? 'LEAD_EXPIRED' : 'LEAD_NOT_OPEN'),
        'currentState' => e($state),
        'message'      => match ($state) {
            'CANCELLED' => 'Bu talep müşteri tarafından iptal edildi.',
            'EXPIRED'   => 'Bu talebin süresi doldu; yeni teklif alınmıyor.',
            default     => 'Bu talep yeni tekliflere kapalıdır.',
        },
    ], 409);
}

// One live offer per pro per lead: withdraw it to bid again.
$pending = $pdo->prepare('SELECT id FROM pro_offers WHERE lead_id = :l AND pro_user_id = :p AND state = "PENDING" LIMIT 1');
$pending->execute([':l' => $leadId, ':p' => $user['id']]);
if ($pendingId = (int)($pending->fetchColumn() ?: 0)) {
    $pdo->rollBack();
    json_response([
        'errorCode' => 'OFFER_ALREADY_PENDING',
        'offerId'   => $pendingId,
        'message'   => 'Bu talepte bekleyen bir teklifin var. Yeni teklif için önce onu geri çek.',
    ], 409);
}

// A placeholder is valid only in the isolated fake checkout.
$subMerchantId = payout_sub_merchant_key($payoutRow, (int)$user['id']);
$stmt = $pdo->prepare(
    'INSERT INTO pro_offers (lead_id, pro_user_id, sub_merchant_id, pro_display_name, category, price_kurus, estimated_duration, warranty_label, proposal_note, state, created_at)
     VALUES (:lead_id, :pro_id, :sub_id, :pro_name, :category, :price_kurus, :duration, :warranty, :note, "PENDING", NOW())'
);
$stmt->execute([
    ':lead_id'     => $leadId,
    ':pro_id'      => $user['id'],
    ':sub_id'      => $subMerchantId,
    ':pro_name'    => mb_substr((string)$user['full_name'], 0, 150),
    ':category'    => mb_substr((string)$lead['category'], 0, 80),
    ':price_kurus' => $priceKurus,
    ':duration'    => mb_substr($estimatedDuration, 0, 80),
    ':warranty'    => mb_substr($warrantyLabel, 0, 120),
    ':note'        => mb_substr($proposalNote, 0, 1500),
]);

$offerId = (int)$pdo->lastInsertId();
quote_store($pdo, $offerId, 1, $quote, $lead['expires_at']);
$pdo->commit();
log_security_audit('PRO_OFFER_SUBMITTED', 'PRO_OFFER', (string)$offerId, ['lead_id' => $leadId, 'price_kurus' => $priceKurus]);

// The lead owner hears about the new offer; the bidding pro never does.
notify_marketplace(db(), [(int)$lead['owner_customer_id']], (int)$user['id'], 'NEW_OFFER', [
    'leadId'     => $leadId,
    'leadTitle'  => mask_phone_numbers((string)($lead['service_title'] ?? '')),
    'proName'    => (string)$user['full_name'],
    'priceKurus' => $priceKurus,
]);

json_response([
    'status' => 'ok',
    'offer'  => quote_attach($pdo, [[
        'offerId'           => $offerId,
        'leadId'            => $leadId,
        'proUserId'         => (int)$user['id'],
        'subMerchantId'     => e($subMerchantId),
        'proDisplayName'    => e((string)$user['full_name']),
        'category'          => e((string)$lead['category']),
        'priceTl'           => round($priceKurus / 100, 2),
        'estimatedDuration' => e($estimatedDuration),
        'warrantyLabel'     => e($warrantyLabel),
        'proposalNote'      => e($proposalNote),
        'state'             => 'PENDING',
    ]])[0],
], 201);
