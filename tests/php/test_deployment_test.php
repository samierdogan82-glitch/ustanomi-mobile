<?php
declare(strict_types=1);

// Exercise the CLI with its real loader in an isolated CyberPanel-style layout.
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/payments/gateway_factory.php';
require_once __DIR__ . '/../../includes/sms/sender_factory.php';
require_once __DIR__ . '/../../includes/push.php';

$root = dirname(__DIR__, 2);
$site = sys_get_temp_dir() . '/ustanomi-g3-' . bin2hex(random_bytes(8));
$web = "$site/public_html";
$cli = 'scripts/check-test-profile.php';
$files = [$cli];
foreach (get_included_files() as $path) {
    if (str_starts_with($path, $root . DIRECTORY_SEPARATOR . 'includes' . DIRECTORY_SEPARATOR)) {
        $files[] = substr($path, strlen($root) + 1);
    }
}
if (!mkdir($site, 0700)) {
    throw new RuntimeException('Cannot create test site');
}

try {
    mkdir("$web/uploads", 0700, true);
    foreach ($files as $file) {
        $dir = dirname("$web/$file");
        if (!is_dir($dir)) {
            mkdir($dir, 0700, true);
        }
        copy("$root/$file", "$web/$file");
    }
    $settings = [
        'USTANOMI_ENV' => 'test',
        'USTANOMI_UPLOAD_ROOT' => realpath("$web/uploads"),
        'PUBLIC_BASE_URL' => 'https://test.ustanomi.com',
        'DB_HOST' => '127.0.0.1',
        'DB_NAME' => 'ustanomi_test',
        'DB_USER' => 'fixture_user',
        'DB_PASS' => bin2hex(random_bytes(12)),
        'USTANOMI_PAYMENT_PROVIDER' => 'fake',
        'ALLOW_FAKE_GATEWAY' => '1',
        'USTANOMI_SMS_PROVIDER' => 'fake',
        'USTANOMI_SMS_FALLBACK' => '0',
    ];
    $cases = [
        'valid test site' => [],
        'valid G3 site' => ['DB_NAME' => 'testu_ustanomi'],
        'other panel tenant' => ['DB_NAME' => 'other_ustanomi'],
        'panel suffix' => ['DB_NAME' => 'testu_ustanomi_live'],
        'panel wrong site' => ['DB_NAME' => 'testu_ustanomi', 'PUBLIC_BASE_URL' => 'https://ustanomi.com'],
        'panel remote host' => ['DB_NAME' => 'testu_ustanomi', 'DB_HOST' => 'db.invalid'],
        'wrong profile' => ['USTANOMI_ENV' => 'production'],
        'unrelated uploads' => ['USTANOMI_UPLOAD_ROOT' => $site],
        'remote database' => ['DB_HOST' => 'db.invalid'],
        'production database' => ['DB_NAME' => 'ustanomi_db'],
        'panel prefix' => ['DB_NAME' => 'panel_ustanomi_test'],
        'root user' => ['DB_USER' => 'root'],
        'missing password' => ['DB_PASS' => ''],
        'production origin' => ['PUBLIC_BASE_URL' => 'https://ustanomi.com'],
        'plain HTTP' => ['PUBLIC_BASE_URL' => 'http://test.ustanomi.com'],
        'real gateway' => ['USTANOMI_PAYMENT_PROVIDER' => 'paytr'],
        'fake gateway disabled' => ['ALLOW_FAKE_GATEWAY' => '0'],
        'real SMS' => ['USTANOMI_SMS_PROVIDER' => 'netgsm'],
        'SMS fallback' => ['USTANOMI_SMS_FALLBACK' => '1'],
        'push enabled' => ['USTANOMI_FCM_SERVICE_ACCOUNT' => 'fixture'],
        'payment key present' => ['PAYTR_MERCHANT_KEY' => 'fixture'],
        'missing marker' => [],
    ];
    file_put_contents("$site/.ustanomi-profile", "test\n");
    foreach ($cases as $label => $changes) {
        if ($label === 'missing marker') {
            unlink("$site/.ustanomi-profile");
        }
        $env = '';
        foreach ($changes + $settings as $name => $value) {
            $env .= "$name=$value\n";
        }
        file_put_contents("$site/ustanomi.env", $env);
        // Do not inherit credentials or overrides from the developer's shell.
        $system = array_intersect_key(getenv(), array_flip(['SystemRoot', 'SYSTEMROOT', 'PATH', 'Path']));
        $process = proc_open([PHP_BINARY, $cli], [1 => ['pipe', 'w'], 2 => ['redirect', 1]], $pipes, $web, $system);
        if (!is_resource($process)) {
            throw new RuntimeException('Cannot start preflight');
        }
        $output = stream_get_contents($pipes[1]);
        fclose($pipes[1]);
        $status = proc_close($process);
        $valid = in_array($label, ['valid test site', 'valid G3 site'], true);
        if ($status !== ($valid ? 0 : 1) || !str_starts_with($output, $valid ? 'PASS G3:' : 'FAIL G3:')
            || str_contains($output, $settings['DB_PASS'])) {
            throw new RuntimeException("FAIL $label (exit $status)");
        }
        echo "PASS $label\n";
    }
} finally {
    $tree = new RecursiveIteratorIterator(new RecursiveDirectoryIterator($site, FilesystemIterator::SKIP_DOTS),
        RecursiveIteratorIterator::CHILD_FIRST);
    foreach ($tree as $entry) {
        $entry->isDir() ? rmdir($entry->getPathname()) : unlink($entry->getPathname());
    }
    rmdir($site);
}
