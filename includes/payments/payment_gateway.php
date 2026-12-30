<?php
declare(strict_types=1);

/**
 * Payment provider abstraction (escrow checkout, webhook, refund). Callers
 * always go through payment_gateway_from_env() (gateway_factory.php) and the
 * PaymentGateway type, never a concrete class directly, so the provider can
 * be swapped with one env var once one is chosen — that choice, the account
 * and the API keys are outside this codebase.
 */

interface PaymentGateway
{
    /**
     * Starts a checkout for $amountKurus. $transactionId is ours (see
     * ledger_transactions.transaction_id), used as the provider-side
     * idempotency/conversation id. Never throws for a provider-side
     * failure (that is CheckoutIntent::failure()); only a missing/invalid
     * credential at construction time (see *::fromEnv()) throws.
     * $buyer carries what hosted-page providers (PayTR) require; a gateway
     * that needs it answers CheckoutIntent::failure() when it is null.
     */
    public function initializeCheckout(string $transactionId, int $amountKurus, ?CheckoutBuyer $buyer = null): CheckoutIntent;

    /**
     * True/current provider-side status for a held payment
     * (escrow_transactions.provider_reference), e.g. to reconcile a webhook
     * that never arrived. Returns null when the provider has no record of it.
     */
    public function retrieveStatus(string $providerReference): ?string;

    /** Refunds $kurus of a previously held payment. Never partial by accident: $kurus is exact. */
    public function refund(string $providerReference, int $kurus): RefundResult;

    /**
     * Verifies an inbound webhook's signature. $headers is $_SERVER (or an
     * equivalent array); each provider reads its own header name from it.
     */
    public function verifyWebhookSignature(string $rawBody, array $headers): bool;
}

/** Customer data a hosted payment page needs (PayTR get-token). */
final class CheckoutBuyer
{
    public function __construct(
        public readonly string $ip,
        public readonly string $email,
        public readonly string $name,
        public readonly string $phone,
        public readonly string $address,
        /** Pages PayTR sends the customer to after 3DS; display only, never order confirmation. */
        public readonly string $okUrl,
        public readonly string $failUrl,
        /** One basket line shown on the payment page, e.g. the job title. */
        public readonly string $itemTitle,
    ) {
    }
}

/**
 * Email for providers that require one when the user signed up by phone
 * only: never a real inbox, never shown to the user.
 */
function checkout_placeholder_email(int $userId): string
{
    return 'u' . max(0, $userId) . '@ustanomi.com';
}

final class CheckoutIntent
{
    public function __construct(
        public readonly bool $ok,
        public readonly string $providerReference,
        /** True when the customer must complete an out-of-app step (3DS) before funds are held. */
        public readonly bool $requiresAction = false,
        /** Set only when requiresAction is true: where the 3DS webview should navigate. */
        public readonly ?string $paymentUrl = null,
        public readonly ?string $error = null,
    ) {
    }

    /** Funds confirmed/held immediately — no 3DS redirect needed (FakeGateway's only case). */
    public static function immediate(string $providerReference): self
    {
        return new self(true, $providerReference);
    }

    /** Customer must complete 3DS at $paymentUrl before escrow_status may move past PENDING_PAYMENT. */
    public static function requiresAction(string $providerReference, string $paymentUrl): self
    {
        return new self(true, $providerReference, true, $paymentUrl);
    }

    public static function failure(string $error): self
    {
        return new self(false, '', false, null, $error);
    }
}

final class RefundResult
{
    public function __construct(
        public readonly bool $ok,
        public readonly ?string $refundReference = null,
        public readonly ?string $error = null,
    ) {
    }

    public static function success(string $refundReference): self
    {
        return new self(true, $refundReference);
    }

    public static function failure(string $error): self
    {
        return new self(false, null, $error);
    }
}
