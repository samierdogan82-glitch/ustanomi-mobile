<?php

declare(strict_types=1);

require_once __DIR__ . '/payment_gateway.php';
require_once __DIR__ . '/gateway_factory.php';
require_once __DIR__ . '/checkout_intent.php';
require_once __DIR__ . '/../finance-ledger.php';
require_once __DIR__ . '/../pdo-security-bootstrap.php'; // can_transition_escrow(), log_security_audit()
require_once __DIR__ . '/../notifications.php';

/**
 * PayTR hosted checkout, stage 2: the callback (bildirim URL) is the only
 * thing that confirms or fails a payment. Pure helpers first (tested
 * without a database), then the DB step api/payment_webhook_paytr.php runs.
 */

/** Where PayTR sends the customer after 3DS (display only); Flutter intercepts api_base + /payment/return. */
function paytr_return_urls(string $publicBase): array
{
    $base = rtrim($publicBase, '/');
    return ['ok' => $base . '/payment/return?result=ok', 'fail' => $base . '/payment/return?result=fail'];
}

/**
 * CheckoutBuyer from the paying user's row (id, email, full_name, phone, city).
 * Phone-only accounts carry a non-routable placeholder email (*.invalid),
 * which is replaced by checkout_placeholder_email().
 */
function checkout_buyer_for(array $user, string $ip, string $itemTitle, string $publicBase): CheckoutBuyer
{
    $email = trim((string)($user['email'] ?? ''));
    if ($email === '' || str_ends_with(strtolower($email), '.invalid') || !filter_var($email, FILTER_VALIDATE_EMAIL)) {
        $email = checkout_placeholder_email((int)($user['id'] ?? 0));
    }
    $urls = paytr_return_urls($publicBase);
    return new CheckoutBuyer(
        $ip,
        $email,
        trim((string)($user['full_name'] ?? '')),
        trim((string)($user['phone'] ?? '')),
        trim((string)($user['city'] ?? '')),
        $urls['ok'],
        $urls['fail'],
        $itemTitle,
    );
}

/** escrow_transactions row written at checkout when the provider answered requiresAction. */
function pending_escrow_transaction_row(string $provider, string $providerReference, int $amountKurus): array
{
    if ($amountKurus <= 0 || $providerReference === '') {
        throw new InvalidArgumentException('pending escrow row needs a reference and a positive amount');
    }
    return [
        'provider'           => $provider,
        'provider_reference' => mb_substr($providerReference, 0, 120),
        'amount_cents'       => $amountKurus,
        'status'             => 'PENDING',
        'webhook_verified'   => 0,
    ];
}

/**
 * What a verified callback should do. $escrowStatus is null when no escrow
 * row has this merchant_oid. Every outcome is answered "OK" (PayTR resends
 * until it gets OK, and duplicates are normal); only a DB error is not.
 * LATE_SUCCESS: the money was taken but the order is already closed (expired
 * or moved on); the row is kept as LATE_PAID for an admin refund.
 *
 * @return 'HOLD'|'FAIL'|'DUPLICATE'|'UNKNOWN_ORDER'|'AMOUNT_MISMATCH'|'STATE_CONFLICT'|'UNKNOWN_STATUS'|'LATE_SUCCESS'
 */
function paytr_callback_action(?string $escrowStatus, string $jobStatus, string $callbackStatus, int $totalAmountKurus, int $expectedKurus, ?int $verifiedCount = null): string
{
    if ($escrowStatus === null) {
        return 'UNKNOWN_ORDER';
    }
    if (in_array($escrowStatus, ['EXPIRED','FAILED'], true)) {
        return $callbackStatus === 'success' ? 'LATE_SUCCESS' : 'DUPLICATE';
    }
    if ($escrowStatus !== 'PENDING') {
        return 'DUPLICATE';
    }
    if ($callbackStatus === 'success') {
        if (!can_transition_escrow($jobStatus, 'FUNDS_HELD_IN_POOL')) {
            return 'LATE_SUCCESS';
        }
        if ($expectedKurus <= 0 || $totalAmountKurus < $expectedKurus ||
            ($totalAmountKurus > $expectedKurus && ($verifiedCount === null || $verifiedCount < 2 || $verifiedCount > 12))) {
            return 'AMOUNT_MISMATCH';
        }
        return 'HOLD';
    }
    if ($callbackStatus === 'failed') {
        return can_transition_escrow($jobStatus, 'PAYMENT_FAILED') ? 'FAIL' : 'STATE_CONFLICT';
    }
    return 'UNKNOWN_STATUS';
}

/** request_code is UNIQUE; a failed job gives its code back so the same lead/offer can be paid again. */
function failed_job_request_code(int $jobId): string
{
    return 'FAILED-' . $jobId;
}

/**
 * Applies a callback whose hash was already verified. Returns the action
 * taken (see paytr_callback_action()). Throws only on a database error, in
 * which case the caller must NOT answer OK so PayTR retries.
 */
function paytr_apply_callback(PDO $pdo, array $post, ?PaytrGateway $gateway = null): string
{
    $oid    = (string)($post['merchant_oid'] ?? '');
    $status = (string)($post['status'] ?? '');
    $total  = (int)($post['total_amount'] ?? 0);
    $count = null;
    $quoted = null;
    // Do not hold row locks during the provider call. The locked read below
    // rechecks the same reference, order price and state before using the reply.
    if ($status === 'success' && $gateway !== null) {
        $pre = $pdo->prepare("SELECT amount_cents FROM escrow_transactions
            WHERE provider='PAYTR' AND provider_reference=? AND status='PENDING'");
        $pre->execute([$oid]);
        $quoted = (int)$pre->fetchColumn();
        if ($quoted > 0 && $total > $quoted) {
            // A failed inquiry must reach the webhook retry response before any write.
            $count = $gateway->verifiedInstallments($oid, $quoted, $total);
        }
    }

    $pdo->beginTransaction();
    try {
        $txStmt = $pdo->prepare(
            "SELECT id, service_request_id, amount_cents, status, checkout_key FROM escrow_transactions
             WHERE provider = 'PAYTR' AND provider_reference = :ref LIMIT 1 FOR UPDATE"
        );
        $txStmt->execute([':ref' => $oid]);
        $tx = $txStmt->fetch() ?: null;

        $job = null;
        if ($tx !== null) {
            $jobStmt = $pdo->prepare('SELECT id, request_code, customer_id, agreed_amount_cents, escrow_status, created_at FROM service_requests WHERE id = :id LIMIT 1 FOR UPDATE');
            $jobStmt->execute([':id' => (int)$tx['service_request_id']]);
            $job = $jobStmt->fetch() ?: null;
        }

        $action = paytr_callback_action(
            $tx !== null && $job !== null ? (string)$tx['status'] : null,
            (string)($job['escrow_status'] ?? ''),
            $status,
            $total,
            (int)($tx['amount_cents'] ?? 0),
            $quoted === (int)($tx['amount_cents'] ?? 0) ? $count : null,
        );
        if ($action === 'HOLD' && (int)$job['agreed_amount_cents'] !== (int)$tx['amount_cents']) {
            $action = 'PRICE_CONFLICT';
        }
        if (in_array($action, ['HOLD','AMOUNT_MISMATCH','PRICE_CONFLICT','LATE_SUCCESS'], true)) {
            paytr_record_amount($pdo, $tx, $total, $count, $action);
        }

        $lead = null;
        if ($action === 'HOLD' || $action === 'FAIL') {
            $leadStmt = $pdo->prepare('SELECT id, accepted_offer_id, service_title, state, service_location FROM leads WHERE assigned_job_id = :code LIMIT 1 FOR UPDATE');
            $leadStmt->execute([':code' => (string)$job['request_code']]);
            $lead = $leadStmt->fetch() ?: null;
        }

        if ($action === 'HOLD') {
            paytr_hold_payment($pdo, $tx, $job, $lead, $oid);
        } elseif ($action === 'FAIL') {
            paytr_fail_payment($pdo, $tx, $job, $lead);
        } elseif ($action === 'LATE_SUCCESS') {
            paytr_mark_late_paid($pdo, $tx, $total);
        }
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }

    log_security_audit('PAYTR_CALLBACK_' . $action, 'ESCROW_TX', $oid, ['status' => $status, 'total_amount' => $total]);
    if ($action === 'HOLD' && $lead !== null) {
        paytr_notify_accepted($pdo, $job, $lead);
    }
    return $action;
}

/** Funds confirmed: escrow HELD, job FUNDS_HELD_IN_POOL, ledger row, losing offers REJECTED. */
function paytr_hold_payment(PDO $pdo, array $tx, array $job, ?array $lead, string $oid): void
{
    $pdo->prepare("UPDATE escrow_transactions SET status = 'HELD', webhook_verified = 1 WHERE id = :id")
        ->execute([':id' => (int)$tx['id']]);
    $pdo->prepare("UPDATE service_requests SET escrow_status = 'FUNDS_HELD_IN_POOL', updated_at = NOW() WHERE id = :id")
        ->execute([':id' => (int)$job['id']]);
    if ($lead === null) {
        return; // job without a lead (admin-created): nothing else to settle
    }
    $offerId = (int)$lead['accepted_offer_id'];
    $offStmt = $pdo->prepare('SELECT id, sub_merchant_id FROM pro_offers WHERE id = :id LIMIT 1');
    $offStmt->execute([':id' => $offerId]);
    $offer = $offStmt->fetch() ?: ['sub_merchant_id' => ''];

    $split = checkout_split((int)$tx['amount_cents'], job_fee_bps($pdo,(int)$job['id'],$job['created_at']));
    $pdo->prepare(
        'INSERT INTO ledger_transactions (
            transaction_id, idempotency_key, lead_id, offer_id, sub_merchant_id,
            total_amount_kurus, sub_merchant_share_kurus, platform_commission_kurus,
            payment_gateway, escrow_status, created_at, escrow_tx_id
         ) VALUES (:tx_id, :idem, :lead_id, :offer_id, :sub_id, :total, :share, :comm, "PAYTR_ESCROW", "HAVUZ_HESAPTA", NOW(), :escrow)'
    )->execute([
        ':tx_id'    => $oid,
        ':escrow'   => $tx['id'],
        ':idem'     => $tx['checkout_key'] ?? 'paytr_' . $oid,
        ':lead_id'  => (int)$lead['id'],
        ':offer_id' => $offerId,
        ':sub_id'   => (string)$offer['sub_merchant_id'],
        ':total'    => (int)$tx['amount_cents'],
        ':share'    => $split['master'],
        ':comm'     => $split['commission'],
    ]);
    $pdo->prepare('UPDATE pro_offers SET state = "REJECTED" WHERE lead_id = :lead_id AND id != :id AND state = "PENDING"')
        ->execute([':lead_id' => (int)$lead['id'], ':id' => $offerId]);
}

/**
 * Payment failed/abandoned: escrow FAILED (or EXPIRED when no callback ever
 * came), job PAYMENT_FAILED (code freed), lead and accepted offer reopened.
 */
function paytr_fail_payment(PDO $pdo, array $tx, array $job, ?array $lead, string $txStatus = 'FAILED'): void
{
    if (!in_array($txStatus, ['FAILED', 'EXPIRED'], true)) {
        throw new InvalidArgumentException('fail status: ' . $txStatus);
    }
    // EXPIRED was decided here, not reported by PayTR: not webhook-verified.
    $pdo->prepare('UPDATE escrow_transactions SET status = :s, webhook_verified = :v, checkout_key = NULL, payment_url = NULL WHERE id = :id')
        ->execute([':s' => $txStatus, ':v' => $txStatus === 'FAILED' ? 1 : 0, ':id' => (int)$tx['id']]);
    $pdo->prepare("UPDATE service_requests SET escrow_status = 'PAYMENT_FAILED', request_code = :code, updated_at = NOW() WHERE id = :id")
        ->execute([':code' => failed_job_request_code((int)$job['id']), ':id' => (int)$job['id']]);
    if ($lead === null || (string)$lead['state'] !== 'OFFER_ACCEPTED') {
        return;
    }
    $pdo->prepare('UPDATE pro_offers SET state = "PENDING" WHERE id = :id AND state = "ACCEPTED"')
        ->execute([':id' => (int)$lead['accepted_offer_id']]);
    $pdo->prepare(
        'UPDATE leads SET state = "OPEN_FOR_OFFERS", accepted_offer_id = NULL, assigned_pro_user_id = NULL,
                          assigned_job_id = NULL, version = version + 1
         WHERE id = :id'
    )->execute([':id' => (int)$lead['id']]);
    if (($lead['service_location'] ?? 'CUSTOMER') === 'WORKSHOP') {
        // Remove the checkout-time pro workshop address snapshot on failed/expired payment.
        $pdo->prepare('DELETE FROM lead_addresses WHERE lead_id = :id')->execute([':id' => (int)$lead['id']]);
    }
}

/** Same notifications the immediate checkout sends, now that the money is held. */
function paytr_notify_accepted(PDO $pdo, array $job, array $lead): void
{
    $offStmt = $pdo->prepare('SELECT pro_user_id, price_kurus FROM pro_offers WHERE id = :id LIMIT 1');
    $offStmt->execute([':id' => (int)$lead['accepted_offer_id']]);
    $offer = $offStmt->fetch();
    if (!$offer) {
        return;
    }
    $custStmt = $pdo->prepare('SELECT full_name FROM users WHERE id = :id LIMIT 1');
    $custStmt->execute([':id' => (int)$job['customer_id']]);
    $losers = $pdo->prepare('SELECT DISTINCT pro_user_id FROM pro_offers WHERE lead_id = :lead_id AND id != :id AND state = "REJECTED"');
    $losers->execute([':lead_id' => (int)$lead['id'], ':id' => (int)$lead['accepted_offer_id']]);
    $winner = (int)$offer['pro_user_id'];
    $ctx = [
        'leadId'       => (int)$lead['id'],
        'leadTitle'    => (string)($lead['service_title'] ?? ''),
        'customerName' => (string)($custStmt->fetchColumn() ?: ''),
        'priceKurus'   => (int)$offer['price_kurus'],
        'jobCode'      => (string)$job['request_code'],
    ];
    notify_marketplace($pdo, [$winner], (int)$job['customer_id'], 'OFFER_ACCEPTED', $ctx);
    notify_marketplace($pdo, array_diff(array_map('intval', array_column($losers->fetchAll(), 'pro_user_id')), [$winner]), (int)$job['customer_id'], 'OFFER_REJECTED', $ctx);
}

/** Money taken for a closed order: kept visible until an admin refunds it. */
function paytr_mark_late_paid(PDO $pdo, array $tx, int $totalKurus): void
{
    $pdo->prepare(
        "UPDATE escrow_transactions SET status = 'LATE_PAID', webhook_verified = 1,
                late_paid_amount_cents = :amt, late_paid_at = :at WHERE id = :id"
    )->execute([':amt' => $totalKurus, ':at' => gmdate('Y-m-d H:i:s'), ':id' => (int)$tx['id']]);
}

/** A PENDING payment older than this had no callback: the customer left the page. */
const PAYMENT_PENDING_GRACE_S = 7200; // PayTR's page closes after 30 min (timeout_limit)

/**
 * Closes abandoned 3DS payments: escrow EXPIRED, job PAYMENT_FAILED, lead and
 * offer reopened (same as a failed callback). One transaction per row, each
 * row re-read under lock so a callback racing the job wins cleanly.
 *
 * @return list<int> ids of the jobs closed
 */
function expire_stale_pending_payments(PDO $pdo, int $now, int $graceSeconds = PAYMENT_PENDING_GRACE_S, bool $dryRun = false, ?PaytrGateway $gateway = null): array
{
    $due = $pdo->prepare(
        "SELECT id, provider, provider_reference FROM escrow_transactions WHERE status = 'PENDING' AND created_at < :cutoff ORDER BY id LIMIT 200"
    );
    $due->execute([':cutoff' => gmdate('Y-m-d H:i:s', $now - $graceSeconds)]);
    $closed = [];
    foreach ($due->fetchAll(PDO::FETCH_ASSOC) as $candidate) {
        $txId = (int)$candidate['id'];
        if (!$dryRun && $candidate['provider'] === 'PAYTR') {
            $provider = $gateway ?? payment_gateway_from_env();
            // Only the explicit no-successful-payment reply (004) permits expiry.
            if (!$provider instanceof PaytrGateway || !$candidate['provider_reference']
                || $provider->retrieveStatus($candidate['provider_reference']) !== null) {
                continue;
            }
        }
        $pdo->beginTransaction();
        try {
            $txStmt = $pdo->prepare("SELECT id, service_request_id, amount_cents, status FROM escrow_transactions WHERE id = :id AND status = 'PENDING'
                AND provider = :provider AND provider_reference = :ref AND created_at < :cutoff" . paytr_lock_clause($pdo));
            $txStmt->execute([':id' => $txId, ':provider' => $candidate['provider'], ':ref' => $candidate['provider_reference'],
                ':cutoff' => gmdate('Y-m-d H:i:s', $now - $graceSeconds)]);
            $tx = $txStmt->fetch() ?: null;
            $job = null;
            if ($tx !== null) {
                $jobStmt = $pdo->prepare('SELECT id, request_code, customer_id, agreed_amount_cents, escrow_status FROM service_requests WHERE id = :id' . paytr_lock_clause($pdo));
                $jobStmt->execute([':id' => (int)$tx['service_request_id']]);
                $job = $jobStmt->fetch() ?: null;
            }
            if ($tx === null || $job === null || !can_transition_escrow((string)$job['escrow_status'], 'PAYMENT_FAILED')) {
                $pdo->rollBack();
                continue;
            }
            $leadStmt = $pdo->prepare('SELECT id, accepted_offer_id, service_title, state, service_location FROM leads WHERE assigned_job_id = :code' . paytr_lock_clause($pdo));
            $leadStmt->execute([':code' => (string)$job['request_code']]);
            $lead = $leadStmt->fetch() ?: null;
            if ($dryRun) {
                $pdo->rollBack();
            } else {
                paytr_fail_payment($pdo, $tx, $job, $lead, 'EXPIRED');
                $pdo->commit();
            }
            $closed[] = (int)$job['id'];
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $e;
        }
    }
    return $closed;
}

/** Row lock on MySQL; SQLite (tests) locks the whole database per transaction. */
function paytr_lock_clause(PDO $pdo): string
{
    return $pdo->getAttribute(PDO::ATTR_DRIVER_NAME) === 'sqlite' ? '' : ' FOR UPDATE';
}
