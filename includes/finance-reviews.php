<?php
declare(strict_types=1);

require_once __DIR__ . '/admin-settlements.php';
require_once __DIR__ . '/payout.php';

/** Parties come from the locked jobs, including older batches without customer IDs in items_json. */
function finance_batch_parties(PDO $pdo, array $admin, int $batchId, int $count): void
{
    $q = $pdo->prepare('SELECT r.master_id,r.customer_id FROM escrow_transactions t
        JOIN service_requests r ON r.id=t.service_request_id WHERE t.payout_batch_id=? FOR UPDATE');
    $q->execute([$batchId]);
    $rows = $q->fetchAll(PDO::FETCH_ASSOC);
    if (!$rows || count($rows) !== $count) {
        throw new DomainException('BATCH_ITEMS_MISMATCH');
    }
    admin_assert_not_party($admin,[...array_column($rows,'master_id'),...array_column($rows,'customer_id')]);
}

/** Called on both sides of approval. Always reconstruct the proposed values under lock. */
function finance_proposal(PDO $pdo, array $admin, string $kind, int $target, array $input): array
{
    if ($kind === 'fee_change') {
        // A linked service provider benefits directly from the global fee.
        if (!empty($admin['linked_user_id'])) {
            $q = $pdo->prepare("SELECT id FROM users WHERE id=? AND role='MASTER' FOR UPDATE");
            $q->execute([$admin['linked_user_id']]);
            admin_assert_not_party($admin,[$q->fetchColumn() ?: null]);
        }
        return ['value'=>$input['value'],'effective_from'=>$input['effective_from']];
    }
    if ($target <= 0) {
        throw new DomainException('TARGET_REQUIRED');
    }
    if ($kind === 'activate_profile') {
        admin_assert_not_party($admin,[$target]);
        $q = $pdo->prepare("SELECT p.* FROM pro_payout_profiles p JOIN users u ON u.id=p.user_id
            WHERE p.user_id=? AND u.role='MASTER' AND u.is_active=1 AND u.is_suspended=0 FOR UPDATE");
        $q->execute([$target]);
        $p = $q->fetch(PDO::FETCH_ASSOC);
        if (!$p || !in_array($p['status'],['READY','PROVIDER_PENDING'],true) || !$p['iban_encrypted']
            || !$p['tax_id_hash'] || trim($p['legal_name']) === '') {
            throw new DomainException('PROFILE_NOT_READY');
        }
        $ref = settlement_ref($input['provider_acceptance_ref'] ?? null);
        $at = (string)($input['provider_accepted_at'] ?? '');
        $key = (string)($input['sub_merchant_key'] ?? '');
        $date = DateTimeImmutable::createFromFormat('!Y-m-d H:i:s',$at,new DateTimeZone('UTC'));
        if (!$date || $date->format('Y-m-d H:i:s') !== $at || $at < '2000-01-01 00:00:00' || $date->getTimestamp() > time()
            || !preg_match('/^[A-Za-z0-9_-]{3,64}$/D',$key) || preg_match('/^IYZ-SM-/i',$key)) {
            throw new DomainException('INVALID_PROVIDER_ACCEPTANCE');
        }
        $used = $pdo->prepare("SELECT user_id FROM pro_payout_profiles WHERE user_id<>? AND provider='PAYTR'
            AND (provider_acceptance_ref=? OR sub_merchant_key=?) LIMIT 1 FOR UPDATE");
        $used->execute([$target,$ref,$key]);
        if ($used->fetchColumn()) {
            throw new DomainException('PROVIDER_ACCEPTANCE_IN_USE');
        }
        return ['provider_acceptance_ref'=>$ref,'provider_accepted_at'=>$at,'sub_merchant_key'=>$key,
            'iban_last4'=>$p['iban_last4'],'binding'=>hash('sha256',serialize($p))];
    }
    if ($kind === 'cancel_batch') {
        $q = $pdo->prepare("SELECT batch_code,items_count,bank_net_kurus,items_json FROM payout_batches
            WHERE id=? AND status='PENDING_APPROVAL' FOR UPDATE");
        $q->execute([$target]);
        if (!($batch = $q->fetch(PDO::FETCH_ASSOC))) {
            throw new DomainException('BATCH_NOT_PENDING');
        }
        finance_batch_parties($pdo,$admin,$target,(int)$batch['items_count']);
        return ['batch_code'=>$batch['batch_code'],'bank_net_kurus'=>$batch['bank_net_kurus'],
            'items_count'=>$batch['items_count'],'binding'=>hash('sha256',$batch['items_json'])];
    }
    $job = finance_job($pdo,$target,true);
    admin_assert_not_party($admin,[(int)$job['master_id'],(int)$job['customer_id']]);
    if ($job['status'] !== 'RELEASED_TO_MASTER' || $job['payout_batch_id'] !== null || !$job['master_id']) {
        throw new DomainException('PAYMENT_NOT_RELEASED');
    }
    if ($kind === 'void_settlement' && $job['settlement']) {
        return ['settlement_id'=>$job['settlement']['settlement_id'],'bank_net_kurus'=>$job['settlement']['bank_net_kurus'],
            'service_invoice'=>$job['settlement']['service_invoice']];
    }
    if ($kind !== 'record_settlement' || $job['settlement']) {
        throw new DomainException('SETTLEMENT_STATE_CONFLICT');
    }
    return ['master_id'=>(int)$job['master_id']] + settlement_calculate((int)$job['amount_cents'],
        $job['refund_kurus'],$job['platform_fee_kurus'],$input);
}

function finance_apply_review(PDO $pdo, array $row, array $data, int $actor): void
{
    $target = (int)$row['target_id'];
    switch ($row['kind']) {
        case 'activate_profile':
            $pdo->prepare("UPDATE pro_payout_profiles SET status='ACTIVE',provider='PAYTR',transfer_method='BANK_FILE',
                sub_merchant_key=?,provider_acceptance_ref=?,provider_accepted_at=? WHERE user_id=?")
                ->execute([$data['sub_merchant_key'],$data['provider_acceptance_ref'],$data['provider_accepted_at'],$target]);
            break;
        case 'fee_change':
            $at = max(gmdate('Y-m-d H:i:s'),$data['effective_from']);
            $pdo->prepare("INSERT INTO platform_settings(setting_key,setting_value_json,effective_from,created_by_admin_id)
                VALUES ('escrow_platform_fee_bps',?,?,?)")->execute([json_encode(['value'=>$data['value']]),$at,$actor]);
            break;
        case 'cancel_batch':
            $upd = $pdo->prepare("UPDATE payout_batches SET status='CANCELLED' WHERE id=? AND status='PENDING_APPROVAL'");
            $upd->execute([$target]);
            if ($upd->rowCount() !== 1) {
                throw new DomainException('BATCH_NOT_PENDING');
            }
            $pdo->prepare('UPDATE escrow_transactions SET payout_batch_id=NULL WHERE payout_batch_id=?')->execute([$target]);
            break;
        case 'record_settlement':
            finance_record_settlement($pdo,finance_job($pdo,$target,true),$data,(int)$row['requested_by'],$row['request_key'],$actor);
            break;
        case 'void_settlement':
            $pdo->prepare('UPDATE payout_settlements SET voided_by=?,voided_at=UTC_TIMESTAMP() WHERE settlement_id=? AND voided_at IS NULL')
                ->execute([$actor,$data['settlement_id']]);
            break;
        default:
            throw new DomainException('UNKNOWN_REVIEW');
    }
}

/** Fee reviews stay in settings (SUPER_ADMIN). All other decisions require FINANCE. */
function finance_review_endpoint(PDO $pdo, array $admin, array $payload, bool $settings = false): never
{
    require_admin_csrf($admin);
    $key = require_idempotency_key();
    $reason = require_admin_reason($payload);
    $action = (string)$payload['action'];
    $actor = (int)$admin['id'];
    $deciding = in_array($action,['approve_review','reject_review'],true);
    $pdo->beginTransaction();
    try {
        $repeat = admin_bind_money_key($pdo,$admin,$key,$settings ? 'settings' : 'finance',$payload);
        if (!$deciding) {
            $kind = $settings ? 'fee_change' : $action;
            $target = (int)match ($kind) {
                'fee_change'=>0, 'activate_profile'=>$payload['user_id'] ?? 0,
                'cancel_batch'=>$payload['batch_id'] ?? 0, default=>$payload['job_id'] ?? 0,
            };
            if ($repeat) {
                $prev = $pdo->prepare('SELECT id,status FROM finance_reviews WHERE request_key=?');
                $prev->execute([$key]);
                $old = $prev->fetch();
                $pdo->commit();
                json_response(['success'=>true,'review_id'=>(int)$old['id'],'status'=>$old['status'],'idempotent_replay'=>true]);
            }
            if ($settings) {
                $payload['effective_from'] = $payload['effective_from'] ?: gmdate('Y-m-d H:i:s');
            }
            $data = finance_proposal($pdo,$admin,$kind,$target,$payload);
            $pdo->prepare('INSERT INTO finance_reviews(kind,target_id,proposal,reason,requested_by,request_key)
                VALUES (?,?,?,?,?,?)')->execute([$kind,$target,json_encode($data,JSON_THROW_ON_ERROR),$reason,$actor,$key]);
            $reviewId = (int)$pdo->lastInsertId();
            $status = 'PENDING';
        } else {
            $reviewId = (int)($payload['review_id'] ?? 0);
            $q = $pdo->prepare('SELECT * FROM finance_reviews WHERE id=? FOR UPDATE');
            $q->execute([$reviewId]);
            $row = $q->fetch(PDO::FETCH_ASSOC);
            if (!$row || ($row['kind']==='fee_change') !== $settings) {
                throw new DomainException('REVIEW_NOT_FOUND');
            }
            if ((int)$row['requested_by'] === $actor) {
                throw new DomainException('FOUR_EYES_REQUIRED');
            }
            if ($row['status'] !== 'PENDING') {
                if ($repeat) {
                    $pdo->commit();
                    json_response(['success'=>true,'status'=>$row['status'],'idempotent_replay'=>true]);
                }
                throw new DomainException('REVIEW_CLOSED');
            }
            $kind = $row['kind'];
            $target = (int)$row['target_id'];
            $data = json_decode($row['proposal'],true,512,JSON_THROW_ON_ERROR);
            $status = $action === 'approve_review' ? 'APPROVED' : 'REJECTED';
            if ($status === 'APPROVED') {
                $current = finance_proposal($pdo,$admin,$kind,$target,$data);
                if (admin_normalize_money_payload($current) !== admin_normalize_money_payload($data)) {
                    throw new DomainException('REVIEW_CHANGED');
                }
                finance_apply_review($pdo,$row,$current,$actor);
            } else {
                finance_review_check_party($pdo,$admin,$kind,$target);
            }
            $pdo->prepare('UPDATE finance_reviews SET status=?,decided_by=?,decided_at=UTC_TIMESTAMP() WHERE id=?')
                ->execute([$status,$actor,$reviewId]);
        }
        admin_audit($admin,strtoupper($kind).'_'.$status,'FINANCE_REVIEW',(string)$reviewId,null,
            ['target_id'=>$target,'review_id'=>$reviewId,'value'=>$data['value'] ?? null],$reason);
        $pdo->commit();
        json_response(['success'=>true,'review_id'=>$reviewId,'status'=>$status]);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        if ($e instanceof DomainException || ($e instanceof PDOException && $e->getCode()==='23000')) {
            $code = $e instanceof DomainException ? $e->getMessage() : 'FINANCE_REVIEW_CONFLICT';
            json_response(['success'=>false,'error'=>$code],$code==='FOUR_EYES_REQUIRED' ? 403 : 409);
        }
        throw $e;
    }
}

function finance_review_check_party(PDO $pdo, array $admin, string $kind, int $target): void
{
    if ($kind === 'activate_profile') {
        admin_assert_not_party($admin,[$target]);
    } elseif ($kind === 'fee_change') {
        if (!empty($admin['linked_user_id'])) {
            $q = $pdo->prepare("SELECT id FROM users WHERE id=? AND role='MASTER'");
            $q->execute([$admin['linked_user_id']]);
            admin_assert_not_party($admin,[$q->fetchColumn() ?: null]);
        }
    } elseif ($kind === 'cancel_batch') {
        $q = $pdo->prepare('SELECT items_count FROM payout_batches WHERE id=? FOR UPDATE');
        $q->execute([$target]);
        finance_batch_parties($pdo,$admin,$target,(int)$q->fetchColumn());
    } else {
        $job = finance_job($pdo,$target,true);
        admin_assert_not_party($admin,[$job['customer_id'],$job['master_id']]);
    }
}
