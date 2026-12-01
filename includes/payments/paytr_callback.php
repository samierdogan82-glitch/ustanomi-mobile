<?php

declare(strict_types=1);

require_once __DIR__ . '/payment_gateway.php';
require_once __DIR__ . '/checkout_intent.php';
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
 *
 * @return 'HOLD'|'FAIL'|'DUPLICATE'|'UNKNOWN_ORDER'|'AMOUNT_MISMATCH'|'STATE_CONFLICT'|'UNKNOWN_STATUS'
 */
function paytr_callback_action(?string $escrowStatus, string $jobStatus, string $callbackStatus, int $totalAmountKurus, int $expectedKurus): string
{
    if ($escrowStatus === null) {
        return 'UNKNOWN_ORDER';
    }
    if ($escrowStatus !== 'PENDING') {
        return 'DUPLICATE';
    }
    if ($callbackStatus === 'success') {
        // total_amount may exceed the price (installment surcharge), never be below it.
        if ($totalAmountKurus < $expectedKurus) {
            return 'AMOUNT_MISMATCH';
        }
        return can_transition_escrow($jobStatus, 'FUNDS_HELD_IN_POOL') ? 'HOLD' : 'STATE_CONFLICT';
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
function paytr_apply_callback(PDO $pdo, array $post): string
{
    $oid    = (string)($post['merchant_oid'] ?? '');
    $status = (string)($post['status'] ?? '');
    $total  = (int)($post['total_amount'] ?? 0);

    $pdo->beginTransaction();
    try {
        $txStmt = $pdo->prepare(
            "SELECT id, service_request_id, amount_cents, status FROM escrow_transactions
             WHERE provider = 'PAYTR' AND provider_reference = :ref LIMIT 1 FOR UPDATE"
        );
        $txStmt->execute([':ref' => $oid]);
        $tx = $txStmt->fetch() ?: null;

        $job = null;
        if ($tx !== null) {
            $jobStmt = $pdo->prepare('SELECT id, request_code, customer_id, agreed_amount_cents, escrow_status FROM service_requests WHERE id = :id LIMIT 1 FOR UPDATE');
            $jobStmt->execute([':id' => (int)$tx['service_request_id']]);
            $job = $jobStmt->fetch() ?: null;
        }

        $action = paytr_callback_action(
            $tx !== null && $job !== null ? (string)$tx['status'] : null,
            (string)($job['escrow_status'] ?? ''),
            $status,
            $total,
            (int)($tx['amount_cents'] ?? 0),
        );

        $lead = null;
        if ($action === 'HOLD' || $action === 'FAIL') {
            $leadStmt = $pdo->prepare('SELECT id, accepted_offer_id, service_title, state FROM leads WHERE assigned_job_id = :code LIMIT 1 FOR UPDATE');
            $leadStmt->execute([':code' => (string)$job['request_code']]);
            $lead = $leadStmt->fetch() ?: null;
        }

        if ($action === 'HOLD') {
            paytr_hold_payment($pdo, $tx, $job, $lead, $oid);
        } elseif ($action === 'FAIL') {
            paytr_fail_payment($pdo, $tx, $job, $lead);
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

    $split = checkout_split((int)$tx['amount_cents']);
    $pdo->prepare(
        'INSERT INTO ledger_transactions (
            transaction_id, idempotency_key, lead_id, offer_id, sub_merchant_id,
            total_amount_kurus, sub_merchant_share_kurus, platform_commission_kurus,
            payment_gateway, escrow_status, created_at
         ) VALUES (:tx_id, :idem, :lead_id, :offer_id, :sub_id, :total, :share, :comm, "PAYTR_ESCROW", "HAVUZ_HESAPTA", NOW())'
    )->execute([
        ':tx_id'    => $oid,
        ':idem'     => 'paytr_' . $oid,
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

/** Payment failed/abandoned: escrow FAILED, job PAYMENT_FAILED (code freed), lead and accepted offer reopened. */
function paytr_fail_payment(PDO $pdo, array $tx, array $job, ?array $lead): void
{
    $pdo->prepare("UPDATE escrow_transactions SET status = 'FAILED', webhook_verified = 1 WHERE id = :id")
        ->execute([':id' => (int)$tx['id']]);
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
