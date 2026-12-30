<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/leads.php';
require_once __DIR__ . '/../includes/offer-versions.php';
require_once __DIR__ . '/../includes/notifications.php';

init_secure_session();
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    json_response(['message'=>'POST gerekli.'],405);
}
$body = read_json_body();
require_valid_csrf($body);
$user = require_authenticated_user(['MASTER','CUSTOMER']);
$uid = (int)$user['id'];
$action = $body['action'] ?? '';
if (!in_array($action, ['propose','approve','decline'], true)) {
    json_response(['message'=>'Geçersiz karar.'],400);
}
foreach (['leadId','offerId','baseVersion','version'] as $field) {
    if (!is_int($body[$field] ?? null) || $body[$field] < 1) {
        json_response(['message'=>'Teklif ve sürüm gerekli.'],400);
    }
}
$id = $body['offerId'];
$leadId = $body['leadId'];
$number = $body['version'];
$propose = $action === 'propose';
$pdo = db();
$pdo->beginTransaction();
try {
    // Same lock order as checkout. The customer cannot submit pro changes.
    $q = $pdo->prepare('SELECT owner_customer_id,state,expires_at FROM leads WHERE id=? FOR UPDATE');
    $q->execute([$leadId]);
    $lead = $q->fetch();
    $q = $pdo->prepare('SELECT pro_user_id,state,warranty_label,estimated_duration,proposal_note FROM pro_offers
        WHERE id=? AND lead_id=? FOR UPDATE');
    $q->execute([$id,$leadId]);
    $offer = $q->fetch();
    if (!$lead || !$offer || ($propose
        ? ($user['role'] !== 'MASTER' || (int)$offer['pro_user_id'] !== $uid || !(int)$user['is_verified_master'])
        : (int)$lead['owner_customer_id'] !== $uid)) {
        $pdo->rollBack();
        json_response(['message'=>'Teklif bulunamadı.'],404);
    }
    if ($offer['state'] !== 'PENDING' || $lead['state'] !== 'OPEN_FOR_OFFERS'
        || ($lead['expires_at'] !== null && $lead['expires_at'] <= gmdate('Y-m-d H:i:s'))
        || offer_warranty_label($offer) === null) {
        throw new DomainException('Teklif kapandı veya yenilenmesi gerekiyor.');
    }
    if ($action !== 'decline' && !lead_matches_pro($pdo, $leadId, (int)$offer['pro_user_id'])) {
        throw new DomainException('Usta bu iş için artık uygun değil.');
    }
    $row = quote_attach($pdo,[['offerId'=>$id]],true)[0];
    $current = $row['quote'] ?? null;
    $pending = $row['proposal'] ?? null;
    if (!$current || $current['version'] !== $body['baseVersion']) {
        throw new DomainException('Teklif güncellendi. Yeniden açın.');
    }
    if ($propose) {
        if ($number !== count($row['versions'])+1 || ($pending && $pending['validUntil'] > time())) {
            throw new DomainException('Sürüm değişti veya müşteri yanıtı bekleniyor.');
        }
        $data = quote_input($body);
        $note = is_string($body['changeNote'] ?? null) ? mask_phone_numbers(trim($body['changeNote'])) : '';
        if ($data['kind'] !== 'FINAL' || mb_strlen($note)<5 || mb_strlen($note)>500 || offer_has_warranty_claim($note)) {
            throw new InvalidArgumentException('Değişikliği açıklayın ve kesin fiyat girin.');
        }
        $source = $body['messageId'] ?? null;
        if ($source !== null) {
            $other = (int)$lead['owner_customer_id'];
            $dm = $pdo->prepare("SELECT 1 FROM dm_messages WHERE id=? AND moderation_state='VISIBLE'
                AND ((sender_user_id=? AND recipient_user_id=?) OR (sender_user_id=? AND recipient_user_id=?))");
            if (!is_int($source) || !$dm->execute([$source,$uid,$other,$other,$uid]) || !$dm->fetchColumn()) {
                throw new InvalidArgumentException('Mesaj bu işin taraflarına ait olmalı.');
            }
        }
        if ($pending) {
            $pdo->prepare("UPDATE offer_versions SET status='EXPIRED' WHERE offer_id=? AND status='PROPOSED'")->execute([$id]);
        }
        quote_store($pdo,$id,$number,$data,$lead['expires_at'],$current['version'],$note,$source);
    } else {
        if (!$pending || $number !== $pending['version'] || $pending['baseVersion'] !== $current['version']
            || $pending['validUntil'] <= time() || ($body['totalKurus'] ?? null) !== $pending['totalKurus']) {
            throw new DomainException('Değişiklik artık geçerli değil. Teklifi yenileyin.');
        }
        if ($action === 'approve') {
            $pdo->prepare("UPDATE offer_versions SET status='REPLACED' WHERE offer_id=? AND status='CURRENT'")->execute([$id]);
            $pdo->prepare('UPDATE pro_offers SET price_kurus=? WHERE id=?')->execute([$pending['totalKurus'],$id]);
        }
        $pdo->prepare('UPDATE offer_versions SET status=?,decided_by=?,decided_at=UTC_TIMESTAMP()
            WHERE offer_id=? AND revision=?')->execute([$action==='approve'?'CURRENT':'DECLINED',$uid,$id,$number]);
    }
    $pdo->commit();
    log_security_audit('OFFER_REVISION_' . strtoupper($action), 'PRO_OFFER', (string)$id, [
        'leadId' => $leadId, 'baseVersion' => $body['baseVersion'], 'version' => $number,
        'totalKurus' => $propose ? $data['totalKurus'] : $pending['totalKurus'],
    ]);
    // Only the other party needs the decision. A revision is not a job award.
    if ($propose) {
        notify_user($pdo, (int)$lead['owner_customer_id'], 'NEW_OFFER', 'Fiyat değişikliği önerildi',
            'Yeni tutarı inceleyip onaylayabilir veya reddedebilirsiniz.', "/requests/$leadId/offers");
    } else {
        notify_user($pdo, (int)$offer['pro_user_id'], 'SYSTEM',
            $action === 'approve' ? 'Fiyat değişikliği onaylandı' : 'Fiyat değişikliği reddedildi',
            'Teklifin güncel tutarını görüntüleyebilirsiniz.', "/requests/$leadId/offer");
    }
    json_response(['status'=>'ok','version'=>$number]);
} catch (Throwable $ex) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    if ($ex instanceof DomainException || $ex instanceof InvalidArgumentException) {
        json_response(['message'=>$ex->getMessage()], $ex instanceof DomainException ? 409 : 400);
    }
    json_response(['message'=>'Teklif değişikliği kaydedilemedi.'],500);
}
