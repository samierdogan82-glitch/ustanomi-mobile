<?php
declare(strict_types=1);

// Only the disposable harness creates this database and process environment.
if (getenv('USTANOMI_ENV') !== 'test' || getenv('USTANOMI_PAYMENT_PROVIDER') !== 'fake'
    || getenv('ALLOW_FAKE_GATEWAY') !== '1' || getenv('USTANOMI_SMS_PROVIDER') !== 'fake'
    || getenv('USTANOMI_FCM_SERVICE_ACCOUNT') || getenv('USTANOMI_SMS_FALLBACK') !== '0'
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    fwrite(STDERR, "Use tests/e2e/isolated.py\n");
    exit(2);
}
require_once __DIR__ . '/job_clients.php';

function step(string $name, bool $ok): void
{
    check($name, $ok);
    if (!$ok) {
        exit(1);
    }
}

function call_api(AppClient $who, string $path, ?array $payload, int $expected = 200): array
{
    [$status, $response] = $who->req($payload === null ? 'GET' : 'POST', '/api/' . $path . '.php', $payload);
    if ($status !== $expected) {
        echo ($response['message'] ?? 'unexpected response') . PHP_EOL;
    }
    step("$path HTTP $status " . ($response['errorCode'] ?? ''), $status === $expected && is_array($response));
    return $response;
}

step('one customer, two distinct pros', count(array_unique([$cust->id, $pro->id, $other->id])) === 3);
$profile = $pdo->prepare("INSERT INTO pro_payout_profiles
    (user_id,legal_name,tax_id_hash,iban_encrypted,iban_masked,iban_last4,provider,sub_merchant_key,status)
    VALUES (?, 'E2E', SHA2('synthetic',256),'dummy','TEST','0000','PAYTR',?,'ACTIVE')");
foreach ([$pro, $other] as $actor) {
    $profile->execute([$actor->id, 'TEST-PRO-' . $actor->id]);
}
$area = $pdo->prepare("INSERT INTO pro_social_profiles (user_id,handle,profession_title,city,district)
    VALUES (?,?,'Özel Mobilya & İç Mimari','Konya','Selçuklu')
    ON DUPLICATE KEY UPDATE city='Konya', district='Selçuklu'");
foreach ([$pro, $other] as $actor) {
    $area->execute([$actor->id, 'pilot' . $actor->id]);
}
$clip = file_get_contents(__DIR__ . '/pilot.mp4');
$uploaded = call_api($pro, 'talent_video_upload', [
    'skillTitle' => 'Özel ölçü mutfak', 'description' => 'Test görüntüsü',
    'durationMs' => 1000, 'video' => new CURLStringFile($clip, 'pilot.mp4', 'video/mp4'),
], 201);
$postId = (int)$uploaded['id'];
$feed = call_api($cust, 'talent_feed', null);
$video = current(array_filter($feed['talents'], fn($t) => $t['id'] === $postId));
step('video belongs to pro A', $video && $video['proUserId'] === $pro->id);
step('video is on the local server', str_starts_with((string)$video['videoUrl'], $base . '/uploads/videos/'));
$media = curl_init($video['videoUrl']);
curl_setopt_array($media, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 10]);
$served = curl_exec($media);
step('N03 MP4 strips metadata and remains playable', str_contains($clip, 'N03_TEST_LOCATION')
    && curl_getinfo($media, CURLINFO_RESPONSE_CODE) === 200 && substr($served, 4, 4) === 'ftyp'
    && !str_contains($served, 'N03_TEST_LOCATION'));
$startAt = strtotime('tomorrow 08:00 UTC');
$draft = ['district'=>'Selçuklu','slotStart'=>$startAt,'slotEnd'=>$startAt + 3600,
    'budgetKurus'=>260000,'privateAddress'=>'Örnek Sokak No 15 Daire 6',
    'serviceTitle' => 'Özel ölçü mutfak', 'category' => 'Özel Mobilya & İç Mimari', 'city' => 'Konya',
    'details' => 'Mutfak için ölçü alınacak.', 'publishImmediately' => true];
$lead = call_api($cust, 'leads', $draft + ['targetProUserId' => $video['proUserId'],
    'sourceTalentPostId' => $video['id']], 201)['lead'];
step('T07 target and source preserved', $lead['targetProUserId'] === $pro->id && $lead['sourceTalentPostId'] === $postId);
$bid = ['laborKurus'=>235000, 'materialKurus'=>0, 'travelKurus'=>15000, 'taxKurus'=>0,
    'totalKurus'=>250000, 'validHours'=>24, 'kind'=>'FINAL', 'exclusions'=>'Malzeme müşteriden.',
    'priceTl' => 2500, 'estimatedDuration' => '1 Gün', 'warrantyLabel' => WARRANTY_PRO,
    'proposalNote' => 'Montaj ve yol dahil'];
step('X08 address absent from lead response', !isset($lead['privateAddress']) && !str_contains(json_encode($lead), 'Daire'));
step('X08 district budget start end', $lead['district'] === 'Selçuklu' && $lead['budgetKurus'] === 260000
    && $lead['slotStart'] === $startAt && $lead['slotEnd'] === $startAt + 3600);
step('X08 private delivery never widens', call_api($other, 'leads', null)['leads'] === []);
$privateBid = $bid + ['leadId' => $lead['leadId']];
$denied = call_api($other, 'pro_offers', $privateBid, 403);
step('other pro cannot bid', $denied['errorCode'] === 'LEAD_TARGETED_TO_OTHER_PRO');
foreach (['12 Ay Ustanomi İşçilik Garantisi', '24 Ay Ustanomi İşçilik Garantisi', ['bad'], null] as $bad) {
    $error = call_api($pro, 'pro_offers', ['warrantyLabel' => $bad] + $privateBid, 400);
    step('X07 invalid warranty rejected', $error['errorCode'] === 'INVALID_WARRANTY');
}
call_api($pro, 'pro_offers', ['proposalNote' => 'Ustanomi garantisi dahildir'] + $privateBid, 400);
$offer = call_api($pro, 'pro_offers', $privateBid, 201)['offer'];
step('X07 explicit pro warranty', $offer['warrantyLabel'] === WARRANTY_PRO);
$checkout = ['offerVersion'=>1,'totalKurus'=>250000,'leadId' => $lead['leadId'], 'offerId' => $offer['offerId'], 'subMerchantId' => $offer['subMerchantId'],
    'idempotencyKey' => bin2hex(random_bytes(12)), 'consents' => ['termsVersion' => USTANOMI_TERMS_VERSION,
    'preInfoAccepted' => true, 'distanceContractAccepted' => true]];
$change = $pdo->prepare('UPDATE pro_offers SET warranty_label=? WHERE id=?');
$change->execute(['12 Ay Ustanomi İşçilik Garantisi', $offer['offerId']]);
[$code, $stale] = $cust->req('GET', '/api/pro_offers.php?leadId=' . $lead['leadId']);
step('X07 no platform promise on stale offer', $code === 200 && str_contains(json_encode($stale), 'Teklif yenilenmeli'));
call_api($cust, 'checkout', $checkout, 409);
step('X07 stale offer has no payment', !(int)$pdo->query("SELECT COUNT(*) FROM escrow_transactions")->fetchColumn());
$change->execute([WARRANTY_PRO, $offer['offerId']]);
$old = $checkout;
$old['consents']['termsVersion'] = '2026-12-15';
call_api($cust, 'checkout', $old, 400);
$pdo->exec("UPDATE pro_payout_profiles SET sub_merchant_key='TEST-REPLACED' WHERE user_id=$pro->id");
call_api($cust, 'checkout', $checkout, 409);
step('X04 stale merchant cannot create a payment', !(int)$pdo->query("SELECT COUNT(*) FROM escrow_transactions")->fetchColumn());
$pdo->exec("UPDATE pro_payout_profiles SET sub_merchant_key='TEST-PRO-$pro->id' WHERE user_id=$pro->id");
$payment = call_api($cust, 'checkout', $checkout);
$id = (int)$payment['jobId'];
step('T13 fake payment 2500 = 300 + 2200', $id > 0 && $payment['totalAmount'] == 2500
    && $payment['platformCommission'] == 300 && $payment['subMerchantShare'] == 2200);
$again = call_api($cust, 'checkout', $checkout);
step('retry returns same transaction', $payment['transactionId'] === $again['transactionId']);
$closed = call_api($cust, 'leads', ['action'=>'cancel', 'leadId'=>$lead['leadId']], 409);
step('X02 accepted lead cannot cancel a paid job', $closed['errorCode'] === 'LEAD_HAS_ACCEPTED_OFFER');
$state = ['action' => 'transition_escrow', 'request_id' => $id];
call_api($pro, 'escrow_jobs', $state + ['next_status' => 'WORK_IN_PROGRESS'], 409);
$jobs = call_api($cust, 'escrow_jobs', null)['requests'];
$visit = array_column($jobs,'visit','id')[$id];
step('X08 customer has address after payment', $jobs[0]['private_address'] === $draft['privateAddress']
    && $jobs[0]['district'] === 'Selçuklu' && strtotime($visit['at']) === $startAt && strtotime($visit['end_at']) === $startAt+3600);
step('X08 hired pro has address', call_api($pro,'escrow_jobs',null)['requests'][0]['private_address'] === $draft['privateAddress']);
step('X08 other pro cannot read address', call_api($other,'escrow_jobs',null)['requests'] === []);
$pdo->exec("UPDATE service_requests SET escrow_status='PENDING_PAYMENT' WHERE id=$id");
step('X08 no address before confirmation', call_api($pro,'escrow_jobs',null)['requests'][0]['private_address'] === null);
$pdo->exec("UPDATE service_requests SET escrow_status='FUNDS_HELD_IN_POOL' WHERE id=$id");
$prompt = $visit['early_prompt'];
step('T26 separate consent required', $visit['consent'] === null && $prompt['version'] === USTANOMI_TERMS_VERSION);
$early = ['action' => 'visit', 'operation' => 'EARLY_START', 'request_id' => $id, 'revision' => 0] + $prompt;
call_api($pro, 'escrow_jobs', $early, 403);
call_api($cust, 'escrow_jobs', ['text' => 'changed'] + $early, 409);
call_api($cust, 'escrow_jobs', ['version' => 'old'] + $early, 409);
call_api($cust, 'escrow_jobs', $early);
call_api($cust, 'escrow_jobs', $early, 409);
call_api($pro, 'escrow_jobs', $state + ['next_status' => 'WORK_IN_PROGRESS'], 409);
// Simulate arrival of the agreed slot in this disposable fixture.
$pdo->exec("UPDATE service_requests SET visit_at = UTC_TIMESTAMP() - INTERVAL 1 MINUTE,
    visit_end_at = UTC_TIMESTAMP() + INTERVAL 59 MINUTE WHERE id=$id");
call_api($pro, 'escrow_jobs', $state + ['next_status' => 'WORK_IN_PROGRESS']);
$jobs = call_api($cust, 'escrow_jobs', null)['requests'];
$record = array_column($jobs,'visit','id')[$id]['consent'];
step('T26 stored consent readable after start', $record['customer_id'] === $cust->id && $record['job_id'] === $id
    && $record['version'] === $prompt['version'] && $record['text'] === $prompt['text'] && strtotime($record['accepted_at']) > 0);
call_api($pro, 'escrow_jobs', ['action' => 'mark_done', 'request_id' => $id]);
call_api($cust, 'escrow_jobs', $state + ['next_status' => 'CUSTOMER_APPROVED_RELEASED']);
$review = ['jobId' => $id, 'stars' => 5, 'comment' => 'Test işi tamamlandı.'];
call_api($cust, 'reviews', $review, 201);
call_api($cust, 'reviews', $review, 403);
step('one review and one approved fake transaction',
    (int)$pdo->query("SELECT COUNT(*) FROM job_reviews WHERE service_request_id = $id")->fetchColumn() === 1
    && $pdo->query("SELECT status FROM escrow_transactions WHERE service_request_id = $id AND provider = 'FAKE'")->fetchAll(PDO::FETCH_COLUMN) === ['RELEASED_TO_MASTER']);
require __DIR__ . '/service_support.php';
unset($bid['warrantyLabel']);
$open = call_api($cust, 'leads', $draft, 201)['lead'];
foreach ([$pro, $other] as $actor) {
    $plain = call_api($actor, 'pro_offers', $bid + ['leadId' => $open['leadId']], 201);
    step('X07 no automatic warranty', $plain['offer']['warrantyLabel'] === WARRANTY_NONE);
}
step('T08 two independent bids on open lead', (int)$pdo->query('SELECT COUNT(DISTINCT pro_user_id) FROM pro_offers WHERE lead_id = ' . (int)$open['leadId'])->fetchColumn() === 2);
call_api($cust, 'leads', ['action'=>'cancel', 'leadId'=>$open['leadId']]);
step('X02 closing an open lead has no refund', (int)$pdo->query('SELECT COUNT(*) FROM admin_dual_approvals')->fetchColumn() === 0);

require_once __DIR__ . '/../../includes/bank-eligibility.php';
// Exercise the bank matching query without an external provider or file export.
$pdo->beginTransaction();
try {
    $tx = (int)$pdo->query("SELECT id FROM escrow_transactions WHERE service_request_id=$id")->fetchColumn();
    $items = [['tx_id'=>$tx, 'master_id'=>$pro->id]];
    step('X04 fake funds excluded', bank_profiles_matching_checkout($pdo,$items,null) === null);
    $pdo->exec("UPDATE escrow_transactions SET provider='PAYTR', webhook_verified=1 WHERE id=$tx");
    $pdo->exec("UPDATE pro_payout_profiles SET provider_acceptance_ref='synthetic', provider_accepted_at=UTC_TIMESTAMP(),
        transfer_method='BANK_FILE' WHERE user_id=$pro->id");
    $profile = $pdo->query("SELECT * FROM pro_payout_profiles WHERE user_id=$pro->id")->fetch();
    $pdo->prepare('UPDATE service_requests SET payout_binding=? WHERE id=?')->execute([payout_live_binding($profile),$id]);
    step('X04 checkout and acceptance match', isset(bank_profiles_matching_checkout($pdo,$items,null)[$pro->id]));
    step('X04 local test cannot authorize export', eligible_bank_profiles($pdo,$items,null) === null);
    $pdo->exec("UPDATE escrow_transactions SET payout_batch_id=71 WHERE id=$tx");
    step('X04 only the matching batch can export', bank_profiles_matching_checkout($pdo,$items,null) === null
        && isset(bank_profiles_matching_checkout($pdo,$items,71)[$pro->id]));
    $pdo->exec("UPDATE pro_payout_profiles SET provider_acceptance_ref=NULL WHERE user_id=$pro->id");
    step('X04 revoked acceptance blocks approved batch', bank_profiles_matching_checkout($pdo,$items,71) === null);
} finally {
    $pdo->rollBack();
}
require __DIR__ . '/lead_schedule_http.php';
require __DIR__ . '/offer_versions_http.php';

// L3: both the stored public copy and the projection of older records are safe.
$rawText = 'Raf montajı 05321234567';
$maskedText = 'Raf montajı 0532123****';
$public = call_api($cust, 'leads', ['serviceTitle'=>$rawText, 'details'=>$rawText,
    'slotStart'=>$startAt+3600, 'slotEnd'=>$startAt+7200] + $draft, 201)['lead'];
$publicId = (int)$public['leadId'];
step('N03 lead title and details masked on create', $public['serviceTitle'] === $maskedText
    && $public['details'] === $maskedText
    && $pdo->query("SELECT details FROM leads WHERE id=$publicId")->fetchColumn() === $maskedText);
$maskedBid = call_api($pro,'pro_offers',['leadId'=>$publicId,'proposalNote'=>$rawText,
    'exclusions'=>$rawText] + $bid,201)['offer'];
step('N03 offer and exclusions masked on create', $maskedBid['proposalNote'] === $maskedText
    && $maskedBid['quote']['exclusions'] === $maskedText
    && $pdo->query("SELECT proposal_note FROM pro_offers WHERE lead_id=$publicId")->fetchColumn() === $maskedText);
$pdo->prepare('UPDATE leads SET service_title=?, details=? WHERE id=?')->execute([$rawText,$rawText,$publicId]);
$pdo->prepare('UPDATE pro_offers SET proposal_note=? WHERE lead_id=?')->execute([$rawText,$publicId]);
$legacy = $search($pro,$publicId)[0];
[$status, $list] = $cust->req('GET','/api/pro_offers.php?leadId=' . $publicId);
step('N03 historical lead and bid masked on read', $status === 200 && $legacy['details'] === $maskedText
    && $legacy['serviceTitle'] === $maskedText && $list['offers'][0]['proposalNote'] === $maskedText
    && $list['offers'][0]['leadTitle'] === $maskedText);
require __DIR__ . '/n03_media_http.php';
require __DIR__ . '/k3_services_http.php';
echo "PASS A02 API flow\n";
