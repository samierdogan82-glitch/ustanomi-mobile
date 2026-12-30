<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/runtime-environment.php';

// Only test synthetic configuration. This script never opens a connection or calls a provider.
function profile_check(string $label, bool $allowed): void
{
    try {
        validate_runtime_environment();
        $valid = true;
    } catch (RuntimeException $exception) {
        $valid = false;
    }
    if ($valid !== $allowed) {
        throw new RuntimeException("FAIL $label");
    }
    echo "PASS $label\n";
}

$mode = runtime_environment();
profile_check("$mode isolated configuration", true);
if ($mode === 'production') {
    foreach (['', 'http://example.invalid', 'https://example.invalid@other.invalid'] as $bad) {
        putenv("USTANOMI_PUBLIC_BASE_URL=$bad");
        profile_check('production refuses missing or unsafe payment origin', false);
    }
    putenv('USTANOMI_PUBLIC_BASE_URL=https://example.invalid');
    putenv('ALLOW_FAKE_GATEWAY=1');
    profile_check('live config refuses fake payment', false);
    putenv('ALLOW_FAKE_GATEWAY=0');
    putenv('DB_NAME=ustanomi_e2e_other');
    profile_check('live config refuses test database', false);
} else {
    foreach (['DB_HOST' => 'example.invalid', 'DB_NAME' => 'ustanomi_db', 'USTANOMI_SMS_PROVIDER' => 'netgsm',
        'USTANOMI_FCM_SERVICE_ACCOUNT' => 'invalid', 'USTANOMI_PAYMENT_PROVIDER' => 'paytr',
        'USTANOMI_UPLOAD_ROOT' => __DIR__, 'USTANOMI_SMS_FALLBACK' => '1'] as $key => $bad) {
        $before = getenv($key);
        putenv("$key=$bad");
        profile_check("$mode refuses mismatched $key", false);
        putenv($before === false ? $key : "$key=$before");
    }
}
putenv('USTANOMI_ENV');
profile_check('missing profile with deployment marker refused', false);
