<?php
declare(strict_types=1);

// Run: php -d extension=pdo_sqlite tests/php/retention_test.php

require_once __DIR__ . '/../../includes/retention.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$src = (string)file_get_contents(__DIR__ . '/../../includes/retention.php');
foreach (RETENTION_PROTECTED_TABLES as $prot) {
    check("retention never deletes from $prot",
        preg_match('/DELETE\s+FROM\s+' . preg_quote($prot, '/') . '\b/i', $src) !== 1);
}
$cli = (string)file_get_contents(__DIR__ . '/../../scripts/retention-purge.php');
check('retention CLI requires CLI SAPI and supports --apply',
    str_contains($cli, "PHP_SAPI !== 'cli'") && str_contains($cli, '--apply') && str_contains($cli, 'RETENTION_PURGE'));

if (extension_loaded('pdo_sqlite')) {
    $db = new PDO('sqlite::memory:');
    $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $db->exec('CREATE TABLE rate_limits (bucket TEXT, subject TEXT, window_start TEXT, hits INT, PRIMARY KEY (bucket, subject, window_start))');
    $db->exec('CREATE TABLE password_reset_tokens (id INTEGER PRIMARY KEY, expires_at TEXT, used_at TEXT NULL)');
    $db->exec('CREATE TABLE auth_sessions (id INTEGER PRIMARY KEY, expires_at TEXT, revoked_at TEXT NULL)');
    $db->exec('CREATE TABLE admin_sessions (id INTEGER PRIMARY KEY, expires_at TEXT, revoked_at TEXT NULL)');
    $db->exec('CREATE TABLE crash_reports (id INTEGER PRIMARY KEY, last_seen_at TEXT)');
    $db->exec('CREATE TABLE dm_media_uploads (filename TEXT PRIMARY KEY, message_id INT NULL, created_at TEXT)');
    $db->exec('CREATE TABLE security_audit_logs (id INTEGER PRIMARY KEY, created_at TEXT)');
    $db->exec('CREATE TABLE ledger_transactions (id INTEGER PRIMARY KEY)');
    $db->exec('INSERT INTO ledger_transactions VALUES (1), (2)');

    $now = strtotime('2026-12-18 12:00:00 UTC');
    $ts = static fn(int $daysAgo): string => gmdate('Y-m-d H:i:s', $now - ($daysAgo * 86400));

    // Seed expired vs fresh rows in every class (+ multi-row batch test on rate_limits)
    $db->prepare('INSERT INTO rate_limits VALUES (?,?,?,1),(?,?,?,1),(?,?,?,1)')
        ->execute(['otp', 's1', $ts(8), 'otp', 's2', $ts(9), 'otp', 'fresh', $ts(2)]);
    $db->prepare('INSERT INTO password_reset_tokens VALUES (1, ?, NULL), (2, ?, ?), (3, ?, NULL)')
        ->execute([$ts(31), $ts(-1), $ts(35), $ts(5)]);
    $db->prepare('INSERT INTO auth_sessions VALUES (1, ?, NULL), (2, ?, ?), (3, ?, NULL)')
        ->execute([$ts(91), $ts(-10), $ts(95), $ts(-10)]);
    $db->prepare('INSERT INTO admin_sessions VALUES (1, ?, NULL), (2, ?, NULL)')
        ->execute([$ts(91), $ts(-5)]);
    $db->prepare('INSERT INTO crash_reports VALUES (1, ?), (2, ?)')
        ->execute([$ts(91), $ts(20)]);
    $db->prepare('INSERT INTO security_audit_logs VALUES (1, ?), (2, ?)')
        ->execute([$ts(731), $ts(100)]);

    $tmp = sys_get_temp_dir() . '/ustanomi_ret_' . bin2hex(random_bytes(6));
    mkdir($tmp . '/dm', 0750, true);
    mkdir($tmp . '/' . USTANOMI_REMOVED_DIR . '/stories', 0750, true);
    mkdir($tmp . '/outside', 0750, true);

    $orphanOldFn = str_repeat('a', 32) . '.jpg';
    $orphanFreshFn = str_repeat('b', 32) . '.jpg';
    $attachedOldFn = str_repeat('c', 32) . '.jpg';
    file_put_contents($tmp . '/dm/' . $orphanOldFn, 'old');
    file_put_contents($tmp . '/dm/' . $orphanFreshFn, 'fresh');
    file_put_contents($tmp . '/dm/' . $attachedOldFn, 'attached');
    $db->prepare('INSERT INTO dm_media_uploads VALUES (?, NULL, ?), (?, NULL, ?), (?, 99, ?)')
        ->execute([$orphanOldFn, $ts(8), $orphanFreshFn, $ts(2), $attachedOldFn, $ts(100)]);

    $quarOld = $tmp . '/' . USTANOMI_REMOVED_DIR . '/stories/old.mp4';
    $quarFresh = $tmp . '/' . USTANOMI_REMOVED_DIR . '/keep.jpg';
    $emptyDir = $tmp . '/' . USTANOMI_REMOVED_DIR . '/empty_sub';
    $outsideTarget = $tmp . '/outside/secret.txt';
    mkdir($emptyDir, 0750, true);
    file_put_contents($quarOld, 'old-q');
    file_put_contents($quarFresh, 'fresh-q');
    file_put_contents($outsideTarget, 'must-survive');
    touch($quarOld, $now - (35 * 86400));
    touch($quarFresh, $now - (5 * 86400));
    $symPath = $tmp . '/' . USTANOMI_REMOVED_DIR . '/escape_link';
    $symlinkCreated = @symlink($tmp . '/outside', $symPath);

    try {
        // Dry-run leaves everything intact
        $dry = retention_purge($db, $tmp, false, $now, 1);
        check('dry-run counts all expired items without deleting',
            !$dry['apply']
            && $dry['counts'] === [
                'rate_limits'           => 2,
                'password_reset_tokens' => 2,
                'auth_sessions'         => 2,
                'admin_sessions'        => 1,
                'crash_reports'         => 1,
                'dm_media_orphans'      => 1,
                'security_audit_logs'   => 1,
                'quarantine_media'      => 1,
            ]
            && $dry['total'] === 11
            && (int)$db->query('SELECT COUNT(*) FROM rate_limits')->fetchColumn() === 3
            && file_exists($tmp . '/dm/' . $orphanOldFn)
            && file_exists($quarOld));

        // Apply deletes only expired records/files, batch=1 exercises loop cleanly
        $app = retention_purge($db, $tmp, true, $now, 1);
        check('apply deletes exact expired counts across batches',
            $app['apply'] && $app['counts'] === $dry['counts'] && $app['total'] === 11);

        check('fresh DB rows and protected tables preserved',
            (int)$db->query('SELECT COUNT(*) FROM rate_limits')->fetchColumn() === 1
            && (int)$db->query('SELECT COUNT(*) FROM password_reset_tokens')->fetchColumn() === 1
            && (int)$db->query('SELECT COUNT(*) FROM auth_sessions')->fetchColumn() === 1
            && (int)$db->query('SELECT COUNT(*) FROM admin_sessions')->fetchColumn() === 1
            && (int)$db->query('SELECT COUNT(*) FROM crash_reports')->fetchColumn() === 1
            && (int)$db->query('SELECT COUNT(*) FROM dm_media_uploads')->fetchColumn() === 2
            && (int)$db->query('SELECT COUNT(*) FROM security_audit_logs')->fetchColumn() === 1
            && (int)$db->query('SELECT COUNT(*) FROM ledger_transactions')->fetchColumn() === 2);

        check('orphan DM file deleted while fresh & attached DM files kept',
            !file_exists($tmp . '/dm/' . $orphanOldFn)
            && file_exists($tmp . '/dm/' . $orphanFreshFn)
            && file_exists($tmp . '/dm/' . $attachedOldFn));

        check('aged quarantine media deleted, empty subdir pruned, fresh & _removed root preserved',
            !file_exists($quarOld)
            && !is_dir($tmp . '/' . USTANOMI_REMOVED_DIR . '/stories')
            && !is_dir($emptyDir)
            && file_exists($quarFresh)
            && is_dir($tmp . '/' . USTANOMI_REMOVED_DIR)
            && file_exists($outsideTarget));

        if ($symlinkCreated) {
            check('symlink inside quarantine was not followed', file_exists($outsideTarget) && is_link($symPath));
        }

        // Second apply run must be a no-op
        $again = retention_purge($db, $tmp, true, $now, 1);
        check('second retention run is idempotent', $again['total'] === 0);
    } finally {
        if ($symlinkCreated && is_link($symPath)) {
            is_dir($symPath) ? @rmdir($symPath) : @unlink($symPath);
        }
        $rmrf = static function (string $p) use (&$rmrf): void {
            if (is_link($p) || is_file($p)) {
                @unlink($p);
                return;
            }
            if (!is_dir($p)) {
                return;
            }
            foreach (scandir($p) ?: [] as $e) {
                if ($e !== '.' && $e !== '..') {
                    $rmrf($p . '/' . $e);
                }
            }
            @rmdir($p);
        };
        $rmrf($tmp);
    }
} else {
    echo "SKIPPED: pdo_sqlite not loaded\n";
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
