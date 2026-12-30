<?php
declare(strict_types=1);

/**
 * Real Linux/age E2E test for scripts/backup.sh & scripts/restore.sh (ND-1 & ND-6).
 *
 * Works both standalone (in .github/workflows/php-api.yml with DB_* env vars)
 * and under tests/e2e/isolated.py --scenario backup_restore (with E2E_ROOT_CNF).
 *
 * Verifies:
 *   1. Fail-closed: empty BACKUP_AGE_RECIPIENT exits non-zero and writes zero files/folders.
 *   2. Real encrypted backup.sh with a conflicting $HOME/.my.cnf (proves ND-6 --defaults-file).
 *   3. Zero plaintext *.sql.gz / *.tar.gz archives; canary string never appears in plaintext.
 *   4. Real restore.sh with the conflicting $HOME/.my.cnf restores exact tables, rows & canary file.
 *   5. Tampered archive (1-byte flip) is rejected by sha256sum -c before touching the target DB.
 *
 * When `age` or `age-keygen` is unavailable: fails if USTANOMI_REQUIRE_AGE=1,
 * otherwise prints "SKIPPED: ..." and exits 0.
 */

$findBin = static function (string $name): ?string {
    $cmd = PHP_OS_FAMILY === 'Windows' ? "where $name 2>NUL" : "command -v $name 2>/dev/null";
    $out = trim((string)@shell_exec($cmd));
    if ($out === '') {
        return null;
    }
    $first = trim(explode("\n", str_replace("\r", '', $out))[0]);
    return $first !== '' ? $first : null;
};

$ageBin = $findBin('age');
$keygenBin = $findBin('age-keygen');
if ($ageBin === null || $keygenBin === null) {
    if (getenv('USTANOMI_REQUIRE_AGE') === '1') {
        fwrite(STDERR, "FAIL: age / age-keygen required (USTANOMI_REQUIRE_AGE=1)\n");
        exit(1);
    }
    echo "SKIPPED: age binary not available\n";
    exit(0);
}

$bashBin = PHP_OS_FAMILY === 'Windows'
    ? (is_file('C:\\Program Files\\Git\\bin\\bash.exe') ? 'C:\\Program Files\\Git\\bin\\bash.exe' : null)
    : $findBin('bash');
if ($bashBin === null || $findBin('sha256sum') === null) {
    if (getenv('USTANOMI_REQUIRE_AGE') === '1') {
        fwrite(STDERR, "FAIL: bash and sha256sum are required\n");
        exit(1);
    }
    echo "SKIPPED: bash or sha256sum not available\n";
    exit(0);
}

$dbHost = (string)(getenv('DB_HOST') ?: '127.0.0.1');
$dbPort = (string)(getenv('DB_PORT') ?: '3306');
$dbName = (string)(getenv('DB_NAME') ?: '');
$dbUser = (string)(getenv('DB_USER') ?: '');
$dbPass = (string)(getenv('DB_PASS') ?: '');
if ($dbName === '' || $dbUser === '') {
    echo "SKIPPED: DB_NAME / DB_USER not set\n";
    exit(0);
}

$mysqlBin = (string)(getenv('E2E_MYSQL') ?: $findBin('mysql') ?: 'mysql');
$mysqldumpBin = (string)(getenv('E2E_MYSQLDUMP') ?: $findBin('mysqldump') ?: 'mysqldump');
$rootCnfEnv = (string)(getenv('E2E_ROOT_CNF') ?: '');

$failures = 0;
$check = static function (string $name, bool $ok, string $detail = '') use (&$failures): void {
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($ok || $detail === '' ? '' : " ($detail)") . "\n";
    if (!$ok) {
        $failures++;
    }
};

$runProc = static function (array $cmd, array $env, ?string $cwd = null): array {
    $proc = proc_open($cmd, [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes, $cwd, $env);
    if (!is_resource($proc)) {
        return [1, '', 'proc_open failed'];
    }
    $out = (string)stream_get_contents($pipes[1]);
    $err = (string)stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    return [proc_close($proc), $out, $err];
};

$rmTree = static function (string $dir) use (&$rmTree): void {
    if (!is_dir($dir)) {
        return;
    }
    $items = scandir($dir) ?: [];
    foreach ($items as $item) {
        if ($item === '.' || $item === '..') {
            continue;
        }
        $p = $dir . '/' . $item;
        if (is_dir($p) && !is_link($p)) {
            $rmTree($p);
        } else {
            @unlink($p);
        }
    }
    @rmdir($dir);
};

$repoRoot = (string)realpath(__DIR__ . '/../..');
$backupSh = $repoRoot . '/scripts/backup.sh';
$restoreSh = $repoRoot . '/scripts/restore.sh';

$token = bin2hex(random_bytes(5));
$canary = 'USTANOMI_AGE_CANARY_' . bin2hex(random_bytes(8));
$tmp = sys_get_temp_dir() . '/ustanomi-age-e2e-' . $token;
$restoreDbOk = 'ustanomi_age_ok_' . $token;
$restoreDbBad = 'ustanomi_age_bad_' . $token;
$canaryUserId = 0;

$pdo = new PDO(
    "mysql:host=$dbHost;port=$dbPort;dbname=$dbName;charset=utf8mb4",
    $dbUser,
    $dbPass,
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);

$adminQuery = static function (string $sql) use ($mysqlBin, $rootCnfEnv, $dbHost, $dbPort, $dbUser, $dbPass, $runProc): void {
    if ($rootCnfEnv !== '' && is_file($rootCnfEnv)) {
        $runProc([$mysqlBin, '--defaults-file=' . $rootCnfEnv, '-e', $sql], $_ENV);
        return;
    }
    $env = array_merge($_ENV, ['MYSQL_PWD' => $dbPass]);
    $runProc([$mysqlBin, '--no-defaults', '--host=' . $dbHost, '--port=' . $dbPort, '--user=' . $dbUser, '-e', $sql], $env);
};

$adminDbExists = static function (string $name) use ($mysqlBin, $rootCnfEnv, $dbHost, $dbPort, $dbUser, $dbPass, $runProc): bool {
    $sql = "SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name = '" . addslashes($name) . "'";
    if ($rootCnfEnv !== '' && is_file($rootCnfEnv)) {
        [, $out] = $runProc([$mysqlBin, '--defaults-file=' . $rootCnfEnv, '-N', '-B', '-e', $sql], $_ENV);
    } else {
        $env = array_merge($_ENV, ['MYSQL_PWD' => $dbPass]);
        [, $out] = $runProc([$mysqlBin, '--no-defaults', '--host=' . $dbHost, '--port=' . $dbPort, '--user=' . $dbUser, '-N', '-B', '-e', $sql], $env);
    }
    return trim($out) === '1';
};

try {
    mkdir($tmp . '/webroot/uploads', 0700, true);
    mkdir($tmp . '/backups', 0700, true);
    mkdir($tmp . '/empty-bk', 0700, true);
    mkdir($tmp . '/restored-uploads', 0700, true);
    mkdir($tmp . '/fake-home', 0700, true);

    // ND-6: conflicting ~/.my.cnf that would break --defaults-extra-file with 1045 Access denied.
    file_put_contents(
        $tmp . '/fake-home/.my.cnf',
        "[client]\nuser=wrong_root_override\npassword=\"wrong_override_pass\"\n"
    );
    chmod($tmp . '/fake-home/.my.cnf', 0600);

    // Temporary env file for backup.sh / restore.sh.
    $envFile = $tmp . '/ustanomi.env';
    file_put_contents(
        $envFile,
        "DB_HOST=$dbHost\nDB_PORT=$dbPort\nDB_NAME=$dbName\nDB_USER=$dbUser\nDB_PASS=\"$dbPass\"\n"
    );
    chmod($envFile, 0600);

    // Seed canary DB row + upload file.
    $pdo->prepare("INSERT INTO users (email,phone,phone_otp_verified,password_hash,full_name,role,is_active,created_at)
        VALUES (?,?,0,'!',?,'CUSTOMER',1,UTC_TIMESTAMP())")
        ->execute(["age-canary-$token@example.invalid", '', $canary]);
    $canaryUserId = (int)$pdo->lastInsertId();
    file_put_contents($tmp . '/webroot/uploads/canary-test.txt', $canary . "\n");

    // Generate disposable age keypair without logging the secret key.
    $idKey = $tmp . '/id.key';
    [$kCode, , $kErr] = $runProc([$keygenBin, '-o', $idKey], $_ENV);
    $pub = '';
    foreach (file($idKey) ?: [] as $line) {
        if (str_starts_with($line, '# public key: ')) {
            $pub = trim(substr($line, 14));
            break;
        }
    }
    $check('ND-1 generates disposable age keypair', $kCode === 0 && str_starts_with($pub, 'age1'), $kErr);

    $baseEnv = array_merge($_ENV, [
        'HOME' => $tmp . '/fake-home',
        'SITE' => 'test.local',
        'SITE_HOME' => $tmp,
        'WEBROOT' => $tmp . '/webroot',
        'ENV_FILE' => $envFile,
        'MYSQL' => $mysqlBin,
        'MYSQLDUMP' => $mysqldumpBin,
        'AGE' => $ageBin,
    ]);

    // 1. Fail-closed when recipient is empty.
    $fcEnv = array_merge($baseEnv, [
        'BACKUP_DIR' => $tmp . '/empty-bk/out',
        'BACKUP_AGE_RECIPIENT' => '',
        'BACKUP_AGE_RECIPIENT_FILE' => '',
    ]);
    [$fcCode, , $fcErr] = $runProc([$bashBin, $backupSh], $fcEnv);
    $check('ND-1 fail-closed without BACKUP_AGE_RECIPIENT creates no folder',
        $fcCode !== 0 && str_contains($fcErr, 'BACKUP_AGE_RECIPIENT') && !is_dir($tmp . '/empty-bk/out'),
        "code=$fcCode err=$fcErr");

    // 2. Real encrypted backup.sh with conflicting HOME/.my.cnf (ND-6).
    $bkEnv = array_merge($baseEnv, [
        'BACKUP_DIR' => $tmp . '/backups',
        'BACKUP_AGE_RECIPIENT' => $pub,
    ]);
    [$bkCode, $bkOut, $bkErr] = $runProc([$bashBin, $backupSh], $bkEnv);
    $dirs = glob($tmp . '/backups/ustanomi-*', GLOB_ONLYDIR) ?: [];
    $bdir = $dirs[0] ?? '';
    $check('ND-1/ND-6 backup.sh succeeds despite conflicting HOME/.my.cnf',
        $bkCode === 0 && $bdir !== ''
        && is_file($bdir . '/db.sql.gz.age')
        && is_file($bdir . '/uploads.tar.gz.age')
        && is_file($bdir . '/manifest.txt')
        && is_file($bdir . '/SHA256SUMS'),
        "code=$bkCode out=$bkOut err=$bkErr");

    // 3. Zero plaintext files and canary absent in plaintext.
    $plainFiles = array_merge(
        glob($bdir . '/*.sql.gz') ?: [],
        glob($bdir . '/*.tar.gz') ?: []
    );
    $dbAgeBytes = (string)file_get_contents($bdir . '/db.sql.gz.age');
    $upAgeBytes = (string)file_get_contents($bdir . '/uploads.tar.gz.age');
    $manifest = (string)file_get_contents($bdir . '/manifest.txt');
    $check('ND-1 backup folder has zero plaintext archives and hides canary',
        $plainFiles === []
        && str_starts_with($dbAgeBytes, "age-encryption.org/v1\n")
        && !str_contains($dbAgeBytes, $canary)
        && !str_contains($upAgeBytes, $canary)
        && !str_contains($manifest, $canary));

    // 4. Real restore.sh with conflicting HOME/.my.cnf (ND-6).
    $rsEnv = array_merge($baseEnv, [
        'BACKUP_AGE_IDENTITY' => $idKey,
    ]);
    if ($rootCnfEnv !== '' && is_file($rootCnfEnv)) {
        $rsEnv['RESTORE_CNF'] = $rootCnfEnv;
    }
    [$rsCode, $rsOut, $rsErr] = $runProc([$bashBin, $restoreSh, $bdir, $restoreDbOk, $tmp . '/restored-uploads'], $rsEnv);
    $restoredPdo = new PDO(
        "mysql:host=$dbHost;port=$dbPort;dbname=$restoreDbOk;charset=utf8mb4",
        $rootCnfEnv === '' ? $dbUser : 'root',
        $rootCnfEnv === '' ? $dbPass : (string)getenv('E2E_ROOT_PASS'),
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
    );
    $restoredCanary = (string)$restoredPdo->query("SELECT full_name FROM users WHERE id = $canaryUserId")->fetchColumn();
    $restoredFile = (string)@file_get_contents($tmp . '/restored-uploads/uploads/canary-test.txt');
    $check('ND-1/ND-6 restore.sh decrypts, matches manifest, and restores canary DB + file',
        $rsCode === 0
        && str_contains($rsOut, '== restore ok')
        && $restoredCanary === $canary
        && trim($restoredFile) === $canary,
        "code=$rsCode out=$rsOut err=$rsErr");
    $restoredPdo = null;

    // 5. Tampered archive rejected by sha256sum -c before DB load.
    $badDir = $tmp . '/backups/tampered';
    mkdir($badDir, 0700, true);
    foreach (['db.sql.gz.age', 'uploads.tar.gz.age', 'manifest.txt', 'SHA256SUMS'] as $f) {
        copy($bdir . '/' . $f, $badDir . '/' . $f);
    }
    $bytes = (string)file_get_contents($badDir . '/db.sql.gz.age');
    $pos = strlen($bytes) - 1;
    $bytes[$pos] = chr(ord($bytes[$pos]) ^ 0xFF);
    file_put_contents($badDir . '/db.sql.gz.age', $bytes);

    [$badCode, $badOut, $badErr] = $runProc([$bashBin, $restoreSh, $badDir, $restoreDbBad], $rsEnv);
    $check('ND-1 tampered archive rejected by sha256sum -c',
        $badCode !== 0
        && str_contains($badOut . $badErr, 'checksum mismatch')
        && !$adminDbExists($restoreDbBad),
        "code=$badCode out=$badOut err=$badErr");
} finally {
    if ($canaryUserId > 0) {
        try {
            $pdo->prepare('DELETE FROM users WHERE id = ?')->execute([$canaryUserId]);
        } catch (Throwable) {
        }
    }
    $adminQuery("DROP DATABASE IF EXISTS `$restoreDbOk`");
    $adminQuery("DROP DATABASE IF EXISTS `$restoreDbBad`");
    $rmTree($tmp);
}

echo PHP_EOL . ($failures === 0 ? 'All age backup/restore E2E checks passed.' : "$failures check(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
