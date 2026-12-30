<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/payments/gateway_factory.php';
require_once __DIR__ . '/../../includes/sms/sender_factory.php';
require_once __DIR__ . '/../../includes/push.php';

function ensure(bool $condition, string $label): void
{
    if (!$condition) {
        throw new RuntimeException("FAIL " . $label);
    }
    echo "PASS $label\n";
}
function refused(callable $fn, string $reason): bool
{
    try {
        $fn();
    } catch (RuntimeException $e) {
        return $e->getMessage() === $reason;
    }
    return false;
}

putenv('ALLOW_FAKE_GATEWAY=1');
foreach (['test', 'development'] as $mode) {
    putenv('USTANOMI_ENV=' . $mode);
    ensure(payment_gateway_from_env('fake') instanceof FakeGateway, "$mode simulated payment");
    ensure(refused(fn() => payment_gateway_from_env('paytr'), 'PAYMENT_PROFILE_MISMATCH'), "$mode refuses PayTR");
    ensure(sms_sender_from_env('netgsm') instanceof FakeSender, "$mode blocks Netgsm");
    ensure(sms_sender_from_env('iletimerkezi') instanceof FakeSender, "$mode blocks Iletimerkezi");
    ensure(fcm_service_account('no-account') === null, "$mode blocks FCM");
    putenv('USTANOMI_UPLOAD_ROOT=');
    ensure(refused('validate_runtime_environment', 'DEPLOYMENT_PROFILE_MISMATCH'), "$mode requires separate storage");
}
putenv('USTANOMI_ENV=production');
putenv('PAYTR_TEST_MODE=1');
ensure(refused(fn() => payment_gateway_from_env('fake'), 'PAYMENT_PROFILE_MISMATCH'), 'production refuses FakeGateway');
ensure(refused(fn() => payment_gateway_from_env('paytr'), 'PAYMENT_PROFILE_MISMATCH'), 'production refuses PayTR test');
putenv('USTANOMI_ENV=typo');
ensure(refused('runtime_environment', 'UNKNOWN_USTANOMI_ENV'), 'unknown profile refused');
