<?php
declare(strict_types=1);

// Run: php tests/php/env_file_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$tmp = tempnam(sys_get_temp_dir(), 'env');
file_put_contents($tmp, "# comment\nDB_NAME=ustanomi_test\nDB_PASS=\"p@ss=word\"\nPUBLIC_BASE_URL='https://ustanomi.com'\nbad key=1\nDB_HOST=should_not_win\n\n");
putenv('DB_HOST=preset');

load_env_file($tmp);

check('reads plain value', getenv('DB_NAME') === 'ustanomi_test');
check('strips double quotes, keeps = in value', getenv('DB_PASS') === 'p@ss=word');
check('strips single quotes', getenv('PUBLIC_BASE_URL') === 'https://ustanomi.com');
check('ignores invalid keys', getenv('bad key') === false);
check('existing env wins', getenv('DB_HOST') === 'preset');

// Second call is a no-op (static guard), even with another file.
file_put_contents($tmp, "DB_NAME=other\n");
load_env_file($tmp);
check('loads only once', getenv('DB_NAME') === 'ustanomi_test');
unlink($tmp);

// --- Request HTTPS detection & CyberPanel deploy doc completeness ------------
check('direct HTTPS=on is detected', function_exists('request_is_https') && request_is_https(['HTTPS' => 'on'], false));
check('HTTPS=off over port 80 is HTTP', function_exists('request_is_https') && !request_is_https(['HTTPS' => 'off', 'SERVER_PORT' => '80'], false));
check('port 443 is detected as HTTPS', function_exists('request_is_https') && request_is_https(['SERVER_PORT' => '443'], false));
check('X-Forwarded-Proto spoofed without TRUST_PROXY is ignored',
    function_exists('request_is_https') && !request_is_https(['HTTP_X_FORWARDED_PROTO' => 'https'], false));
check('X-Forwarded-Proto=https behind TRUST_PROXY=true is honored',
    function_exists('request_is_https') && request_is_https(['HTTP_X_FORWARDED_PROTO' => 'https, http'], true));

$bootstrapSrc = (string)file_get_contents(__DIR__ . '/../../includes/pdo-security-bootstrap.php');
check('init_secure_session sets session.cookie_secure ini dynamically',
    str_contains($bootstrapSrc, "ini_set('session.cookie_secure', \$isHttps ? '1' : '0')"));

$deployDoc = (string)file_get_contents(__DIR__ . '/../../docs/DEPLOY_CYBERPANEL.md');
check('DEPLOY_CYBERPANEL documents sodium, openssl and curl PHP extensions',
    str_contains($deployDoc, 'sodium') && str_contains($deployDoc, 'openssl') && str_contains($deployDoc, 'curl'));
check('DEPLOY_CYBERPANEL documents ADMIN_TOTP_KEY and PayTR env variables',
    str_contains($deployDoc, 'ADMIN_TOTP_KEY=')
    && str_contains($deployDoc, 'USTANOMI_PAYMENT_PROVIDER=paytr')
    && str_contains($deployDoc, 'PAYTR_MERCHANT_ID=')
    && str_contains($deployDoc, 'PAYTR_MERCHANT_KEY=')
    && str_contains($deployDoc, 'PAYTR_MERCHANT_SALT='));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
