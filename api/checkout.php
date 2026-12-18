<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/escrow-jobs.php';
require_once __DIR__ . '/../includes/lead-schedule.php';
require_once __DIR__ . '/../includes/offer-versions.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/consent.php';
require_once __DIR__ . '/../includes/payout.php';
require_once __DIR__ . '/../includes/payments/gateway_factory.php';
require_once __DIR__ . '/../includes/payments/checkout_intent.php';
require_once __DIR__ . '/../includes/payments/paytr_callback.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);

// The lead's owner pays, also after becoming a pro (ownership checked below).
$user           = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$leadId         = (int)($payload['leadId'] ?? 0);
$offerId        = (int)($payload['offerId'] ?? 0);
$subMerchantId  = trim((string)($payload['subMerchantId'] ?? ''));
// K17: the key is scoped to the caller, so another user's key can never
// return someone else's transaction (it used to be read before ownership).
$clientKey      = preg_replace('/[^A-Za-z0-9_\-]/', '', (string)($payload['idempotencyKey'] ?? ('chk_' . $leadId . '_' . $offerId))) ?? '';
$idempotencyKey = 'u' . (int)$user['id'] . ':' . substr($clientKey !== '' ? $clientKey : ('chk_' . $leadId . '_' . $offerId), 0, 80);

if ($leadId <= 0 || $offerId <= 0 || $subMerchantId === '') {
    json_response(['status' => 'error', 'message' => 'Geçersiz ödeme veya teklif parametresi.'], 400);
}

// Ön bilgilendirme + mesafeli sözleşme: the customer must have ticked both
// boxes for the current text version before any money moves.
$consentErrors = checkout_consent_errors($payload['consents'] ?? null);
if ($consentErrors !== []) {
    json_response(consent_error_payload($consentErrors), 400);
}
$consentIp = consent_client_ip($_SERVER);

$pdo = db();
$pdo->exec('SET TRANSACTION ISOLATION LEVEL READ COMMITTED');
$pdo->beginTransaction();

try {
    // 1. Check idempotency to prevent double-charge
    $idemStmt = $pdo->prepare(
        'SELECT transaction_id, lead_id, offer_id, total_amount_kurus, sub_merchant_share_kurus, platform_commission_kurus, escrow_status,
            (SELECT revision FROM offer_versions v WHERE v.offer_id=ledger_transactions.offer_id AND v.status="CURRENT") AS revision
         FROM ledger_transactions
         WHERE idempotency_key = :idem
         LIMIT 1'
    );
    $idemStmt->execute([':idem' => $idempotencyKey]);
    $existingTx = $idemStmt->fetch();

    if ($existingTx) {
        if ((int)$existingTx['offer_id'] !== $offerId || (int)$existingTx['lead_id'] !== $leadId
            || !$existingTx['revision'] || (int)$existingTx['revision'] !== ($payload['offerVersion'] ?? null)
            || (int)$existingTx['total_amount_kurus'] !== ($payload['totalKurus'] ?? null)) {
            throw new DomainException('Ödeme anahtarı bu teklif sürümüne ait değil.');
        }
        $pdo->commit();
        json_response([
            'status'             => 'ok',
            'transactionId'      => e((string)$existingTx['transaction_id']),
            'offerVersion'       => (int)$existingTx['revision'],
            'totalKurus'         => (int)$existingTx['total_amount_kurus'],
            'totalAmount'        => round(((int)$existingTx['total_amount_kurus']) / 100, 2),
            'subMerchantShare'   => round(((int)$existingTx['sub_merchant_share_kurus']) / 100, 2),
            'platformCommission' => round(((int)$existingTx['platform_commission_kurus']) / 100, 2),
            'escrowStatus'       => e((string)$existingTx['escrow_status']),
        ]);
    }

    // 2. Lock lead and verify ownership & OPEN_FOR_OFFERS state
    $leadStmt = $pdo->prepare(
        'SELECT id, owner_customer_id, state, service_title, category, city, district, slot_start, slot_end, service_location, visit_kind, details, expires_at
         FROM leads
         WHERE id = :lead_id
         LIMIT 1
         FOR UPDATE'
    );
    $leadStmt->execute([':lead_id' => $leadId]);
    $lead = $leadStmt->fetch();

    if (!$lead) {
        throw new RuntimeException('Hizmet talebi bulunamadı.');
    }
    if ((int)$lead['owner_customer_id'] !== (int)$user['id']) {
        throw new RuntimeException('Yalnızca talebin sahibi olan müşteri teklif kabul edebilir.');
    }
    if ((string)$lead['state'] !== 'OPEN_FOR_OFFERS') {
        throw new RuntimeException('Bu talep için daha önce bir teklif kabul edilmiş veya talep kapatılmış.');
    }
    // Expired but not yet marked EXPIRED by the lifecycle job.
    if (!empty($lead['expires_at']) && strtotime((string)$lead['expires_at'] . ' UTC') <= time()) {
        throw new RuntimeException('Bu talebin süresi doldu.');
    }

    // 3. Lock selected offer and use server-side price_kurus (never trust client amount)
    $offerStmt = $pdo->prepare(
        'SELECT id, pro_user_id, sub_merchant_id, price_kurus, state, pro_display_name,
                estimated_duration, warranty_label, proposal_note
         FROM pro_offers
         WHERE id = :offer_id AND lead_id = :lead_id
         LIMIT 1
         FOR UPDATE'
    );
    $offerStmt->execute([':offer_id' => $offerId, ':lead_id' => $leadId]);
    $offer = $offerStmt->fetch();

    if (!$offer || (string)$offer['state'] !== 'PENDING') {
        throw new RuntimeException('Seçilen uzman teklifi artık geçerli değil.');
    }
    // Historical rows can predate masking at submission.
    foreach (['service_title', 'details', 'category', 'city'] as $field) {
        $lead[$field] = mask_phone_numbers((string)$lead[$field]);
    }
    foreach (['proposal_note', 'estimated_duration'] as $field) {
        $offer[$field] = mask_phone_numbers((string)$offer[$field]);
    }
    if (offer_warranty_label($offer) === null) {
        throw new RuntimeException('Garanti koşulları güncel değil. Ustadan yeni teklif isteyin.');
    }
    // The client's subMerchantId must be the offer's own, and the pro must
    // still be able to take work (not suspended, still verified).
    if (!hash_equals((string)$offer['sub_merchant_id'], $subMerchantId)) {
        throw new RuntimeException('Seçilen uzman teklifi artık geçerli değil.');
    }
    $proOk = $pdo->prepare("SELECT 1 FROM users WHERE id = :id AND role = 'MASTER' AND is_active = 1 AND is_suspended = 0 AND is_verified_master = 1 FOR UPDATE");
    $proOk->execute([':id' => (int)$offer['pro_user_id']]);
    if (!$proOk->fetchColumn()) {
        throw new RuntimeException('Bu uzman şu an iş alamıyor.');
    }
    if (!lead_matches_pro($pdo, $leadId, (int)$offer['pro_user_id'])) {
        throw new RuntimeException('Usta artık bu bölge veya saat aralığı için uygun değil.');
    }
    if ($lead['service_location'] === 'WORKSHOP') {
        // Snapshot the selected pro's address. A failed payment may reopen the lead.
        $workshop = $pdo->prepare('SELECT workshop_address FROM pro_social_profiles WHERE user_id=? FOR UPDATE');
        $workshop->execute([$offer['pro_user_id']]);
        $address = (string)$workshop->fetchColumn();
        if (mb_strlen(trim($address)) < 8) {
            throw new RuntimeException('Atölye adresi artık geçerli değil.');
        }
        $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?,?)
            ON DUPLICATE KEY UPDATE private_address=?')->execute([$leadId, $address, $address]);
    }
    // The payout profile may have changed since the bid: without a ready one
    // the released money would have nowhere to go (payout batches skip it).
    $payoutStmt = $pdo->prepare('SELECT user_id, provider, sub_merchant_key, status, provider_acceptance_ref, provider_accepted_at, transfer_method FROM pro_payout_profiles WHERE user_id = :id LIMIT 1 FOR UPDATE');
    $payoutStmt->execute([':id' => (int)$offer['pro_user_id']]);
    $profile = $payoutStmt->fetch() ?: null;
    if (!payout_eligible($profile, (string)$offer['sub_merchant_id'])) {
        throw new RuntimeException('Bu uzmanın ödeme bilgileri güncelleniyor; teklif şu an kabul edilemiyor. Biraz sonra tekrar deneyin veya başka bir teklif seçin.');
    }

    // The early idempotency read may predate a concurrent decision under REPEATABLE READ.
    $priced = quote_attach($pdo, [['offerId'=>$offerId] + $offer], true)[0];
    $offer['quote'] = quote_for_payment($priced, $payload, time());
    $offer['approvedChanges'] = array_values(array_filter($priced['versions'],
        static fn(array $v): bool => $v['decidedAt'] !== null && in_array($v['status'], ['CURRENT','REPLACED'], true)));

    // 4. Kuruş-exact 88% Sub-Merchant / 12% Platform Commission Split-Payment calculation
    $totalKurus      = (int)$offer['price_kurus'];
    $split           = checkout_split($totalKurus);
    $commissionKurus = $split['commission'];
    $masterKurus     = $split['master'];
    $transactionId   = 'UST-TX-' . date('Ymd') . '-' . strtoupper(bin2hex(random_bytes(4)));
    $assignedJobId   = 'JOB-' . $leadId . '-' . $offerId;

    // Stage 1 of the two-stage checkout (docs/ROADMAP.md:726): ask the
    // provider to start the charge. FakeGateway always answers immediately
    // (no 3DS redirect, no real money moves), so every branch below this
    // point is unchanged. A real provider that answers requiresAction
    // instead leaves the job at PENDING_PAYMENT and hands back paymentUrl;
    // api/payment_webhook.php (stage 2) moves it to FUNDS_HELD_IN_POOL once
    // the provider confirms.
    try {
        $gateway = payment_gateway_from_env();
    } catch (RuntimeException $e) {
        $pdo->rollBack();
        log_security_audit('PAYMENT_GATEWAY_NOT_CONFIGURED', 'SERVICE_REQUEST', null);
        json_response(['status' => 'error', 'message' => 'Ödeme sistemi şu anda kullanılamıyor.'], 503);
    }
    // Hosted-page providers (PayTR) need the payer's contact data.
    $buyerStmt = $pdo->prepare('SELECT id, email, full_name, phone FROM users WHERE id = :id LIMIT 1');
    $buyerStmt->execute([':id' => (int)$user['id']]);
    $buyerRow = ($buyerStmt->fetch() ?: $user) + ['city' => (string)($lead['city'] ?? '')]; // address: the job's city
    $publicBase = (string)(getenv('USTANOMI_PUBLIC_BASE_URL') ?: ('https://' . (string)($_SERVER['HTTP_HOST'] ?? 'ustanomi.com')));
    $buyer = checkout_buyer_for($buyerRow, $consentIp, (string)($lead['service_title'] ?? ''), $publicBase);
    if ($offer['quote']['validUntil'] <= time()) {
        throw new DomainException('Teklifin geçerlilik süresi doldu.');
    }
    $intent  = $gateway->initializeCheckout($transactionId, $totalKurus, $buyer);
    if (!$intent->ok) {
        throw new RuntimeException('Ödeme başlatılamadı: ' . ($intent->error ?? 'bilinmeyen hata'));
    }

    // 5. Transition winning offer -> ACCEPTED, sibling offers -> REJECTED, lead -> OFFER_ACCEPTED
    $accStmt = $pdo->prepare('UPDATE pro_offers SET state = "ACCEPTED" WHERE id = :id');
    $accStmt->execute([':id' => $offerId]);

    $updLead = $pdo->prepare(
        'UPDATE leads
         SET state = "OFFER_ACCEPTED",
             accepted_offer_id = :offer_id,
             assigned_pro_user_id = :pro_id,
             assigned_job_id = :job_id,
             version = version + 1
         WHERE id = :lead_id'
    );
    $updLead->execute([
        ':offer_id' => $offerId,
        ':pro_id'   => (int)$offer['pro_user_id'],
        ':job_id'   => $assignedJobId,
        ':lead_id'  => $leadId,
    ]);

    // 5b. Create the escrow job the customer and pro will drive through escrow_jobs.php
    $job = checkout_job_row($lead, $offer, $totalKurus, $assignedJobId);
    $job['escrow_status'] = checkout_escrow_status_for_intent($intent->requiresAction);
    $jobStmt = $pdo->prepare(
        'INSERT INTO service_requests (request_code, customer_id, master_id, category, city, district, title, description, agreed_amount_cents, escrow_status, visit_at, visit_end_at, service_location, visit_kind, created_at)
         VALUES (:request_code, :customer_id, :master_id, :category, :city, :district, :title, :description, :amount, :status, :start, :end, :location, :kind, NOW())'
    );
    $jobStmt->execute([
        ':request_code' => $job['request_code'],
        ':customer_id'  => $job['customer_id'],
        ':master_id'    => $job['master_id'],
        ':category'     => $job['category'],
        ':city'         => $job['city'],
        ':district'     => $job['district'],
        ':location'     => $lead['service_location'],
        ':kind'         => $lead['visit_kind'],
        ':start'        => $lead['slot_start'],
        ':end'          => $lead['slot_end'],
        ':title'        => $job['title'],
        ':description'  => $job['description'],
        ':amount'       => $job['agreed_amount_cents'],
        ':status'       => $job['escrow_status'],
    ]);
    $jobId = (int)$pdo->lastInsertId();

    // 5c. Keep the two checkout consents with the job they were given for.
    record_checkout_consent($pdo, (int)$user['id'], $consentIp, $jobId);
    // 5d. ...and the filled-in particulars they agreed to (receipt + legal copy).
    record_checkout_agreement($pdo, $jobId, $leadId, checkout_agreement_snapshot(
        $lead, $offer, (int)$user['id'], (string)($user['full_name'] ?? ''), $totalKurus, $split,
        USTANOMI_TERMS_VERSION, gmdate('Y-m-d H:i:s')
    ), $consentIp);

    // Pilot service checkouts: do not infer an early start from the payment checkboxes.
    $pdo->prepare('UPDATE service_requests r JOIN checkout_agreements a ON a.service_request_id = r.id
        SET r.visit_early_until = DATE_ADD(a.accepted_at, INTERVAL 14 DAY), r.payout_binding = ? WHERE r.id = ?')
        ->execute([payout_test_mode() ? null : payout_live_binding($profile), $jobId]);

    if ($intent->requiresAction) {
        // 3DS required (PayTR): a PENDING escrow row links the provider's
        // reference to this job. The ledger entry, rejecting the other offers
        // and every notification wait for the callback
        // (api/payment_webhook_paytr.php); a failed payment reopens the lead.
        $pending = pending_escrow_transaction_row(payment_provider_code($gateway), $intent->providerReference, $totalKurus);
        $pdo->prepare(
            'INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status, webhook_verified, created_at)
             VALUES (:req_id, :provider, :ref, :amount, :status, :verified, NOW())'
        )->execute([
            ':req_id'   => $jobId,
            ':provider' => $pending['provider'],
            ':ref'      => $pending['provider_reference'],
            ':amount'   => $pending['amount_cents'],
            ':status'   => $pending['status'],
            ':verified' => $pending['webhook_verified'],
        ]);
        $pdo->commit();
        log_security_audit('SPLIT_PAYMENT_CHECKOUT_PENDING', 'SERVICE_REQUEST', (string)$jobId, [
            'lead_id'     => $leadId,
            'offer_id'    => $offerId,
            'total_kurus' => $totalKurus,
        ]);
        json_response([
            'status'         => 'ok',
            'escrowStatus'   => 'PENDING_PAYMENT',
            'requiresAction' => true,
            'offerVersion'   => $offer['quote']['version'],
            'totalKurus'     => $totalKurus,
            // A URL for the webview, not HTML: never entity-escape it.
            'paymentUrl'     => (string)$intent->paymentUrl,
            'returnBaseUrl'  => rtrim($publicBase, '/'),
            'jobId'          => $jobId,
            'jobCode'        => e($assignedJobId),
        ]);
    }

    // Funds held: the other offers lose now. Remember who before the UPDATE so they can be told.
    $losersStmt = $pdo->prepare('SELECT DISTINCT pro_user_id FROM pro_offers WHERE lead_id = :lead_id AND id != :id AND state = "PENDING"');
    $losersStmt->execute([':lead_id' => $leadId, ':id' => $offerId]);
    $rejectedProIds = array_map('intval', array_column($losersStmt->fetchAll(), 'pro_user_id'));

    $rejStmt = $pdo->prepare('UPDATE pro_offers SET state = "REJECTED" WHERE lead_id = :lead_id AND id != :id AND state = "PENDING"');
    $rejStmt->execute([':lead_id' => $leadId, ':id' => $offerId]);

    // 6. Insert ledger transaction
    $txStmt = $pdo->prepare(
        'INSERT INTO ledger_transactions (
            transaction_id, idempotency_key, lead_id, offer_id, sub_merchant_id,
            total_amount_kurus, sub_merchant_share_kurus, platform_commission_kurus,
            payment_gateway, escrow_status, created_at
         ) VALUES (
            :tx_id, :idem, :lead_id, :offer_id, :sub_id,
            :total, :share, :comm, "IYZICO_ESCROW", "HAVUZ_HESAPTA", NOW()
         )'
    );
    $txStmt->execute([
        ':tx_id'    => $transactionId,
        ':idem'     => mb_substr($idempotencyKey, 0, 96),
        ':lead_id'  => $leadId,
        ':offer_id' => $offerId,
        ':sub_id'   => (string)$offer['sub_merchant_id'],
        ':total'    => $totalKurus,
        ':share'    => $masterKurus,
        ':comm'     => $commissionKurus,
    ]);

    // 6b. escrow_transactions HELD row (docs/s0-durum.md G2): same
    // transaction as the ledger insert above, so admin refund
    // (api/admin/escrow.php, api/admin/disputes.php) has a
    // provider_reference to act on. Never skipped on this (the only
    // reachable) path.
    $escrowTx = escrow_transaction_row($intent->providerReference, $totalKurus);
    $escrowTxStmt = $pdo->prepare(
        'INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status, webhook_verified, created_at)
         VALUES (:req_id, :provider, :ref, :amount, :status, :verified, NOW())'
    );
    $escrowTxStmt->execute([
        ':req_id'   => $jobId,
        ':provider' => $escrowTx['provider'],
        ':ref'      => $escrowTx['provider_reference'],
        ':amount'   => $escrowTx['amount_cents'],
        ':status'   => $escrowTx['status'],
        ':verified' => $escrowTx['webhook_verified'],
    ]);

    $pdo->commit();

    // Winner -> /jobs, every other bidder -> their view of the lead. The customer acted, so is never notified.
    $notifCtx = [
        'leadId'       => $leadId,
        'leadTitle'    => (string)($lead['service_title'] ?? ''),
        'customerName' => (string)($user['full_name'] ?? ''),
        'priceKurus'   => $totalKurus,
        'jobCode'      => $assignedJobId,
    ];
    notify_marketplace($pdo, [(int)$offer['pro_user_id']], (int)$user['id'], 'OFFER_ACCEPTED', $notifCtx);
    notify_marketplace($pdo, array_diff($rejectedProIds, [(int)$offer['pro_user_id']]), (int)$user['id'], 'OFFER_REJECTED', $notifCtx);

    log_security_audit('SPLIT_PAYMENT_CHECKOUT_LOCKED', 'LEDGER_TX', $transactionId, [
        'lead_id'          => $leadId,
        'offer_id'         => $offerId,
        'total_kurus'      => $totalKurus,
        'sub_share_kurus'  => $masterKurus,
        'commission_kurus' => $commissionKurus,
    ]);

    json_response([
        'status'             => 'ok',
        'transactionId'      => e($transactionId),
        'offerVersion'       => $offer['quote']['version'],
        'totalKurus'         => $totalKurus,
        'totalAmount'        => round($totalKurus / 100, 2),
        'subMerchantShare'   => round($masterKurus / 100, 2),
        'platformCommission' => round($commissionKurus / 100, 2),
        'escrowStatus'       => 'HAVUZ_HESAPTA',
        'requiresAction'     => false,
        'jobId'              => $jobId,
        'jobCode'            => e($assignedJobId),
    ]);
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    json_response(['status' => 'error', 'message' => $e instanceof DomainException || get_class($e) === RuntimeException::class
        ? e($e->getMessage()) : 'Ödeme başlatılamadı.'], 409);
}
