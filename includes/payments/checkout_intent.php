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
