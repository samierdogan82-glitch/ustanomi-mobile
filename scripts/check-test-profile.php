<?php
declare(strict_types=1);

// G3 preflight only. Never connects to a database or calls a provider.
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/payments/gateway_factory.php';
require_once __DIR__ . '/../includes/sms/sender_factory.php';
require_once __DIR__ . '/../includes/push.php';

$step = 'test profile';
try {
    load_env_file();
    if (runtime_environment() !== 'test') {
        throw new RuntimeException();
    }
    $step = 'profile marker, uploads, database or provider isolation';
    validate_runtime_environment();

    $step = 'test HTTPS origin';
    if (!in_array(getenv('PUBLIC_BASE_URL'), ['https://test.ustanomi.com', 'https://test.ustanomi.com/'], true)) {
        throw new RuntimeException();
    }
    $step = 'test database credentials';
    $user = strtolower(trim((string)getenv('DB_USER')));
    if ($user === '' || $user === 'root' || (string)getenv('DB_PASS') === '') {
        throw new RuntimeException();
    }
    $step = 'simulated services';
    if (!(payment_gateway_from_env() instanceof FakeGateway)
        || !(sms_sender_from_env() instanceof FakeSender)
        || fcm_service_account() !== null) {
        throw new RuntimeException();
    }
} catch (Throwable $e) {
    // Never expose environment values or underlying exception messages.
    fwrite(STDERR, "FAIL G3: $step\n");
    exit(1);
}

echo "PASS G3: test configuration only (no DB, HTTPS or admin login attempted)\n";
