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
 * override). Fail-closed: this project has no APP_ENV/IS_PRODUCTION
 * distinction, so instead of "refuse in production" the rule is "refuse
 * unless explicitly opted in" — FakeGateway never touches the network and
 * approves every charge/refund instantly, so an accidental deployment with
 * it active would let checkouts succeed without any real money moving.
 * Returns FakeGateway only when ALLOW_FAKE_GATEWAY is exactly "1" and the
 * provider is exactly "fake"; every other case throws (no silent fallback).
 */
function payment_gateway_from_env(?string $provider = null): PaymentGateway
{
    $provider = strtolower(trim($provider ?? (string)(getenv('USTANOMI_PAYMENT_PROVIDER') ?: 'fake')));
    if ($provider === 'fake' && getenv('ALLOW_FAKE_GATEWAY') === '1') {
        return new FakeGateway();
    }
    throw new RuntimeException('PAYMENT_GATEWAY_NOT_CONFIGURED');
}
