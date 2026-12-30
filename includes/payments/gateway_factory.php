<?php
declare(strict_types=1);

require_once __DIR__ . '/../runtime-environment.php';
require_once __DIR__ . '/payment_gateway.php';
require_once __DIR__ . '/fake_gateway.php';
require_once __DIR__ . '/paytr_gateway.php';

/**
 * USTANOMI_PAYMENT_PROVIDER values this factory understands: 'fake' (tests,
 * opt-in only) and 'paytr' (PaytrGateway::fromEnv(); the merchant account
 * and keys come from the server env, never this codebase).
 */
const PAYMENT_PROVIDERS = ['fake', 'paytr'];

/**
 * Picks the PaymentGateway for USTANOMI_PAYMENT_PROVIDER (or the given
 * override). Explicit environments cannot switch between test and real
 * providers. FakeGateway never touches the network and
 * approves every charge/refund instantly, so an accidental deployment with
 * it active would let checkouts succeed without any real money moving.
 * Returns FakeGateway only when ALLOW_FAKE_GATEWAY is exactly "1" and the
 * provider is exactly "fake"; every other case throws (no silent fallback).
 */
function payment_gateway_from_env(?string $provider = null): PaymentGateway
{
    $provider = strtolower(trim($provider ?? (string)(getenv('USTANOMI_PAYMENT_PROVIDER') ?: 'fake')));
    if ((local_environment() && $provider !== 'fake')
        || (runtime_environment() === 'production' && ($provider !== 'paytr' || getenv('PAYTR_TEST_MODE') !== '0'))) {
        throw new RuntimeException('PAYMENT_PROFILE_MISMATCH');
    }
    if ($provider === 'fake' && getenv('ALLOW_FAKE_GATEWAY') === '1') {
        return new FakeGateway();
    }
    if ($provider === 'paytr') {
        return PaytrGateway::fromEnv(); // throws PAYTR_CREDENTIALS_MISSING when unset
    }
    throw new RuntimeException('PAYMENT_GATEWAY_NOT_CONFIGURED');
}

/** escrow_transactions.provider value for a gateway. */
function payment_provider_code(PaymentGateway $gateway): string
{
    return $gateway instanceof PaytrGateway ? 'PAYTR' : 'FAKE';
}
