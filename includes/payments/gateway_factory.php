<?php
declare(strict_types=1);

require_once __DIR__ . '/payment_gateway.php';
require_once __DIR__ . '/fake_gateway.php';

/**
 * USTANOMI_PAYMENT_PROVIDER values this factory understands. Only 'fake' is
 * implemented: provider choice (iyzico, PayTR, …), the merchant account and
 * API keys are outside this codebase (see docs/ROADMAP.md:727). Add a case
 * here (and a new *Gateway::fromEnv() class next to fake_gateway.php) once
 * one is chosen — nothing else needs to change, same as sms_sender_from_env().
 */
const PAYMENT_PROVIDERS = ['fake'];

/**
 * Picks the PaymentGateway for USTANOMI_PAYMENT_PROVIDER (or the given
 * override), defaulting to FakeGateway so an unconfigured or misconfigured
 * deployment never charges or refunds real money.
 */
function payment_gateway_from_env(?string $provider = null): PaymentGateway
{
    $provider = strtolower(trim($provider ?? (string)(getenv('USTANOMI_PAYMENT_PROVIDER') ?: 'fake')));
    return match ($provider) {
        default => new FakeGateway(),
    };
}
