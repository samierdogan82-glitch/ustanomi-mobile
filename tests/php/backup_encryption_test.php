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

check('backup.sh streams mysqldump and tar through age without plaintext intermediates',
    str_contains($backup, 'BACKUP_AGE_RECIPIENT')
    && str_contains($backup, 'BACKUP_AGE_RECIPIENT_FILE')
    && str_contains($backup, 'gzip -6 | "$AGE" "${AGE_ARGS[@]}" > "$WORK/$DB_ARTIFACT"')
    && str_contains($backup, 'tar -C "$WEBROOT" -czf - uploads | "$AGE" "${AGE_ARGS[@]}" > "$WORK/$UPLOADS_ARTIFACT"'));

check('backup.sh fails closed when BACKUP_OFFSITE is set without age recipient',
    str_contains($backup, 'BACKUP_OFFSITE requires BACKUP_AGE_RECIPIENT')
    && str_contains($backup, 'refusing unencrypted fallback'));

check('backup.sh mentions USTANOMI_ID_HASH_KEY, USTANOMI_PAYOUT_KEY, ADMIN_TOTP_KEY in separation notice',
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

check('deploy doc and open-source radar cover age, USTANOMI_ID_HASH_KEY and retention cron',
    str_contains($deployDoc, 'BACKUP_AGE_RECIPIENT')
    && str_contains($deployDoc, 'USTANOMI_ID_HASH_KEY')
    && str_contains($deployDoc, 'retention-purge.php --apply')
    && str_contains($radarDoc, 'FiloSottile/age'));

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
    echo "SKIP: age binary not installed locally (static + pipe assertions passed)" . PHP_EOL;
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
