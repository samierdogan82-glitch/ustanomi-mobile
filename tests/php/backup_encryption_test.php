<?php
declare(strict_types=1);

// Run: php tests/php/backup_encryption_test.php

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$backup = (string)file_get_contents(__DIR__ . '/../../scripts/backup.sh');
$restore = (string)file_get_contents(__DIR__ . '/../../scripts/restore.sh');
$deployDoc = (string)file_get_contents(__DIR__ . '/../../docs/DEPLOY_CYBERPANEL.md');
$radarDoc = (string)file_get_contents(__DIR__ . '/../../docs/OPEN_SOURCE_RADAR.md');

check('SD-6 backup.sh always streams through age with zero plaintext fallback',
    str_contains($backup, 'BACKUP_AGE_RECIPIENT')
    && str_contains($backup, 'BACKUP_AGE_RECIPIENT_FILE')
    && !str_contains($backup, 'BACKUP_ALLOW_PLAINTEXT')
    && !str_contains($backup, 'DB_ARTIFACT="db.sql.gz"')
    && str_contains($backup, 'gzip -6 | "$AGE" "${AGE_ARGS[@]}" > "$WORK/$DB_ARTIFACT"')
    && str_contains($backup, 'tar -C "$WEBROOT" -czf - uploads | "$AGE" "${AGE_ARGS[@]}" > "$WORK/$UPLOADS_ARTIFACT"'));

check('SD-6 backup.sh mentions USTANOMI_ID_HASH_KEY, USTANOMI_PAYOUT_KEY, ADMIN_TOTP_KEY',
    str_contains($backup, 'USTANOMI_PAYOUT_KEY')
    && str_contains($backup, 'USTANOMI_ID_HASH_KEY')
    && str_contains($backup, 'ADMIN_TOTP_KEY'));

check('restore.sh auto-detects .age vs legacy archives and streams decryption',
    str_contains($restore, 'db.sql.gz.age')
    && str_contains($restore, 'uploads.tar.gz.age')
    && str_contains($restore, 'BACKUP_AGE_IDENTITY')
    && str_contains($restore, '"$AGE" -d -i "$BACKUP_AGE_IDENTITY" "$SRC/$DB_ARCHIVE" | gzip -dc')
    && str_contains($restore, '"$AGE" -d -i "$BACKUP_AGE_IDENTITY" "$SRC/$UPLOADS_ARCHIVE" | tar -C "$UPLOADS_TO" -xzf -')
    && str_contains($restore, 'DB_ARCHIVE="db.sql.gz"'));

check('SD-4/SD-7 DEPLOY_CYBERPANEL env template includes USTANOMI_ID_HASH_KEY and runs retention after backup',
    str_contains($deployDoc, 'USTANOMI_ID_HASH_KEY=base64-32-bayt-kimlik-anahtari')
    && str_contains($deployDoc, '15 4 * * *')
    && str_contains($deployDoc, 'BACKUP_AGE_RECIPIENT')
    && str_contains($deployDoc, 'age-keygen -o ustanomi-backup-age.key')
    && str_contains($deployDoc, 'e2c2b53..eb76304')
    && str_contains($radarDoc, 'FiloSottile/age'));

check('ND-6 backup.sh and restore.sh use --defaults-file="$CNF" (never --defaults-extra-file)',
    substr_count($backup, '--defaults-file="$CNF"') === 3
    && substr_count($restore, '--defaults-file="$CNF"') === 3
    && !str_contains($backup, '--defaults-extra-file')
    && !str_contains($restore, '--defaults-extra-file'));

// Live fail-closed invocation when bash is available: missing BACKUP_AGE_RECIPIENT exits non-zero and writes no folder.
$bashBin = PHP_OS_FAMILY === 'Windows'
    ? (is_file('C:\\Program Files\\Git\\bin\\bash.exe') ? 'C:\\Program Files\\Git\\bin\\bash.exe' : null)
    : trim((string)@shell_exec('command -v bash 2>/dev/null'));
if (is_string($bashBin) && $bashBin !== '') {
    $tmp = sys_get_temp_dir() . '/ust_bk_' . bin2hex(random_bytes(5));
    $bkDir = $tmp . '/backups';
    $envFile = $tmp . '/ustanomi.env';
    @mkdir($tmp . '/web', 0700, true);
    file_put_contents($envFile, "DB_NAME=test_db\nDB_USER=test_user\nDB_PASS=secret\n");
    $toPosix = static fn(string $p): string => PHP_OS_FAMILY === 'Windows'
        ? '/' . strtolower($p[0]) . str_replace('\\', '/', substr($p, 2))
        : $p;
    $scriptPath = $toPosix((string)realpath(__DIR__ . '/../../scripts/backup.sh'));
    $procEnv = array_merge($_ENV, [
        'ENV_FILE'   => $toPosix($envFile),
        'BACKUP_DIR' => $toPosix($bkDir),
        'WEBROOT'    => $toPosix($tmp . '/web'),
        'BACKUP_AGE_RECIPIENT'      => '',
        'BACKUP_AGE_RECIPIENT_FILE' => '',
    ]);
    $proc = proc_open([$bashBin, $scriptPath], [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes, null, $procEnv);
    if (is_resource($proc)) {
        stream_get_contents($pipes[1]);
        $err = (string)stream_get_contents($pipes[2]);
        fclose($pipes[1]);
        fclose($pipes[2]);
        $code = proc_close($proc);
        check('SD-6 backup.sh fails closed without recipient and creates no folder',
            $code !== 0 && str_contains($err, 'BACKUP_AGE_RECIPIENT') && !is_dir($bkDir));
    }
    @unlink($envFile);
    @rmdir($tmp . '/web');
    @rmdir($tmp);
}

$which = PHP_OS_FAMILY === 'Windows' ? @shell_exec('where age 2>NUL') : @shell_exec('command -v age 2>/dev/null');
$keygen = PHP_OS_FAMILY === 'Windows' ? @shell_exec('where age-keygen 2>NUL') : @shell_exec('command -v age-keygen 2>/dev/null');
if (is_string($which) && trim($which) !== '' && is_string($keygen) && trim($keygen) !== '') {
    $tmp = sys_get_temp_dir() . '/ustanomi_age_' . bin2hex(random_bytes(5));
    mkdir($tmp, 0700, true);
    $keyFile = $tmp . '/id.key';
    shell_exec('age-keygen -o ' . escapeshellarg($keyFile) . ' 2>&1');
    $pub = '';
    foreach (file($keyFile) ?: [] as $line) {
        if (str_starts_with($line, '# public key: ')) {
            $pub = trim(substr($line, 14));
        }
    }
    $plain = $tmp . '/plain.txt';
    $enc = $tmp . '/plain.txt.age';
    $dec = $tmp . '/out.txt';
    file_put_contents($plain, 'ustanomi-backup-roundtrip');
    shell_exec('age -r ' . escapeshellarg($pub) . ' -o ' . escapeshellarg($enc) . ' ' . escapeshellarg($plain));
    shell_exec('age -d -i ' . escapeshellarg($keyFile) . ' -o ' . escapeshellarg($dec) . ' ' . escapeshellarg($enc));
    check('live age encrypt/decrypt round-trip works', file_get_contents($dec) === 'ustanomi-backup-roundtrip');
    @unlink($plain);
    @unlink($enc);
    @unlink($dec);
    @unlink($keyFile);
    @rmdir($tmp);
} else {
    echo "SKIP: age binary not installed locally (real age round-trip requires Linux/CI or VPS)" . PHP_EOL;
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
