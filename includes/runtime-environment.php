<?php
declare(strict_types=1);

/** Explicit profiles for separate deployments. Unconfigured legacy installs keep their current settings. */
function runtime_environment(): string
{
    $mode = strtolower(trim((string)getenv('USTANOMI_ENV')));
    if (!in_array($mode, ['', 'development', 'test', 'production'], true)) {
        throw new RuntimeException('UNKNOWN_USTANOMI_ENV');
    }
    return $mode;
}

function local_environment(): bool
{
    return in_array(runtime_environment(), ['development', 'test'], true);
}

function payment_public_base(): string
{
    $url = trim((string)getenv('USTANOMI_PUBLIC_BASE_URL'));
    if ($url === '' && runtime_environment() !== 'production') {
        return 'https://ustanomi.com';
    }
    if (!preg_match('~\Ahttps://[a-z0-9.-]+(?::[0-9]{1,5})?/?\z~i', $url)
        || !filter_var($url, FILTER_VALIDATE_URL)) {
        throw new RuntimeException('PAYMENT_PUBLIC_BASE_REQUIRED');
    }
    return rtrim($url, '/');
}

function validate_runtime_environment(): void
{
    $mode = runtime_environment();
    $marker = dirname(__DIR__, 2) . '/.ustanomi-profile';
    if ($mode === '' && !is_file($marker)) {
        return;
    }
    // The app's upload handlers use this deployment's own uploads/ directory.
    $uploads = realpath(__DIR__ . '/../uploads');
    $configured = (string)getenv('USTANOMI_UPLOAD_ROOT');
    if ($mode === '' || $configured === '' || $uploads === false || realpath($configured) !== $uploads
        || is_link(__DIR__ . '/../uploads')
        || trim((string)@file_get_contents($marker)) !== $mode) {
        throw new RuntimeException('DEPLOYMENT_PROFILE_MISMATCH');
    }
    $name = (string)getenv('DB_NAME');
    $provider = strtolower(trim((string)getenv('USTANOMI_PAYMENT_PROVIDER')));
    if (!local_environment()) {
        payment_public_base();
        if ($name === '' || strcasecmp($name, 'testu_ustanomi') === 0 || preg_match('/^ustanomi_(dev|test|e2e|ci)(_|$)/i', $name)
            || getenv('ALLOW_FAKE_GATEWAY') === '1' || $provider !== 'paytr'
            || getenv('PAYTR_TEST_MODE') !== '0') {
            throw new RuntimeException('PRODUCTION_PROFILE_MISMATCH');
        }
        return;
    }
    $prefix = $mode === 'test' ? '(?:test|e2e)' : 'dev';
    // CyberPanel assigns this exact name to the isolated G3 site.
    $panelTest = $mode === 'test' && $name === 'testu_ustanomi'
        && in_array(getenv('PUBLIC_BASE_URL'), ['https://test.ustanomi.com', 'https://test.ustanomi.com/'], true);
    if (getenv('DB_HOST') !== '127.0.0.1'
        || (!$panelTest && !preg_match('/^ustanomi_' . $prefix . '(?:_[a-z0-9]+)*$/D', $name))
        || $provider !== 'fake' || getenv('ALLOW_FAKE_GATEWAY') !== '1'
        || getenv('USTANOMI_SMS_PROVIDER') !== 'fake' || getenv('USTANOMI_SMS_FALLBACK') === '1'
        || getenv('USTANOMI_FCM_SERVICE_ACCOUNT') || getenv('PAYTR_MERCHANT_ID')
        || getenv('PAYTR_MERCHANT_KEY') || getenv('PAYTR_MERCHANT_SALT')
        || getenv('NETGSM_PASSWORD') || getenv('ILETIMERKEZI_API_KEY')) {
        throw new RuntimeException('LOCAL_PROFILE_MISMATCH');
    }
}
