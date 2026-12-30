<?php
declare(strict_types=1);

/**
 * Pure decision helper for api/checkout.php's two-stage split
 * (docs/ROADMAP.md:726): whether the customer must complete 3DS before
 * funds count as held. Kept separate from CheckoutIntent (payment_gateway.php)
 * so the branch is unit-tested without constructing a PaymentGateway.
 */

/** service_requests.escrow_status once PaymentGateway::initializeCheckout() has answered. */
function checkout_escrow_status_for_intent(bool $requiresAction): string
{
    return $requiresAction ? 'PENDING_PAYMENT' : 'FUNDS_HELD_IN_POOL';
}

/**
 * escrow_transactions row for a checkout the provider confirmed immediately
 * (requiresAction=false — FakeGateway's only case today). Written by
 * api/checkout.php in the same transaction as the job/ledger rows, so a
 * failure anywhere rolls all three back together (docs/s0-durum.md G2).
 *
 * 'FAKE' requires database/migrations/2026_11_30_escrow_transactions_fake_provider.sql
 * (escrow_transactions.provider has no other value today — only FakeGateway
 * is implemented, see docs/PAKET3_PLAN.md). webhook_verified is 0 because
 * this row was written directly by checkout.php, not confirmed by a real
 * webhook call.
 *
 * @return array<string,mixed> column => value
 */
function escrow_transaction_row(string $providerReference, int $amountKurus): array
{
    if ($amountKurus <= 0) {
        throw new InvalidArgumentException('amountKurus must be positive');
    }
    if ($providerReference === '') {
        throw new InvalidArgumentException('providerReference must not be empty');
    }
    return [
        'provider'           => 'FAKE',
        'provider_reference' => mb_substr($providerReference, 0, 120),
        'amount_cents'       => $amountKurus,
        'status'             => 'HELD',
        'webhook_verified'   => 0,
    ];
}

/**
 * Kurus-exact split at the agreed rate, shared by api/checkout.php
 * (immediate) and the PayTR callback (after 3DS).
 *
 * @return array{commission: int, master: int}
 */
function checkout_split(int $totalKurus, int $feeBps = 1200): array
{
    if ($totalKurus < 0 || $feeBps < 0 || $feeBps > 10000) {
        throw new InvalidArgumentException('INVALID_SPLIT_INPUT');
    }
    $commission = intdiv($totalKurus * $feeBps + 5000, 10000);
    return ['commission' => $commission, 'master' => $totalKurus - $commission];
}
