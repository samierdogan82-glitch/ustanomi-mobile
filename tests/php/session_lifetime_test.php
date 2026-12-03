<?php
declare(strict_types=1);

// Run: php tests/php/session_lifetime_test.php   (exit code 1 on failure)
// Mobile "remember me": the PHP session must outlive the default 24 idle
// minutes, otherwise the app's cookie dies between two uses.

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$src = (string)file_get_contents(__DIR__ . '/../../includes/pdo-security-bootstrap.php');
check('gc_maxlifetime is set from USTANOMI_SESSION_LIFETIME (30 days default)',
    str_contains($src, "getenv('USTANOMI_SESSION_LIFETIME') ?: 2592000") && str_contains($src, "ini_set('session.gc_maxlifetime', (string)\$lifetime)"));
check('cookie lifetime follows the same value', str_contains($src, "'lifetime' => \$lifetime,") && !str_contains($src, "'lifetime' => 0,"));
check('never below one hour', str_contains($src, 'if ($lifetime < 3600)'));
check('documented in the deploy guide', str_contains((string)file_get_contents(__DIR__ . '/../../docs/DEPLOY_CYBERPANEL.md'), 'USTANOMI_SESSION_LIFETIME'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
