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

check('SD-4 retention durations match §2.5 specification exactly', RETENTION_DAYS === [
    'security_audit_logs'   => 730,
    'admin_sessions'        => 30,
    'auth_sessions'         => 60,
    'password_reset_tokens' => 30,
    'rate_limits'           => 1,
    'crash_reports'         => 90,
    'dm_media_orphans'      => 1,
    'quarantine_media'      => 30,
    'lead_addresses'        => 30,
    'deleted_job_records'   => 1095,
]);

$src = (string)file_get_contents(__DIR__ . '/../../includes/retention.php');
foreach (RETENTION_PROTECTED_TABLES as $prot) {
    check("retention never deletes from $prot",
        preg_match('/DELETE\s+FROM\s+' . preg_quote($prot, '/') . '\b/i', $src) !== 1);
}
$cli = (string)file_get_contents(__DIR__ . '/../../scripts/retention-purge.php');
check('SD-1 retention CLI calls defined retention_uploads_root() and requires CLI SAPI',
    str_contains($cli, "PHP_SAPI !== 'cli'")
    && str_contains($cli, 'retention_uploads_root()')
    && !str_contains($cli, 'upload_root_dir(')
    && str_contains($cli, '--apply')
    && str_contains($cli, 'RETENTION_PURGE'));

if (extension_loaded('pdo_sqlite')) {
    $db = new PDO('sqlite::memory:');
    $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $db->exec('CREATE TABLE users (id INTEGER PRIMARY KEY, deleted_at TEXT NULL)');
    $db->exec('CREATE TABLE leads (id INTEGER PRIMARY KEY, state TEXT, updated_at TEXT, assigned_job_id TEXT NULL, details TEXT)');
    $db->exec('CREATE TABLE lead_addresses (lead_id INTEGER PRIMARY KEY, private_address TEXT)');
    $db->exec('CREATE TABLE service_requests (id INTEGER PRIMARY KEY, request_code TEXT, customer_id INT, master_id INT NULL, title TEXT, description TEXT, agreed_amount_cents INT, escrow_status TEXT, updated_at TEXT)');
    $db->exec('CREATE TABLE uploaded_documents (id INTEGER PRIMARY KEY, service_request_id INT NULL, lead_id INT NULL, doc_category TEXT, stored_filename TEXT)');
    $db->exec('CREATE TABLE rate_limits (bucket TEXT, subject TEXT, window_start TEXT, hits INT, PRIMARY KEY (bucket, subject, window_start))');
    $db->exec('CREATE TABLE password_reset_tokens (id INTEGER PRIMARY KEY, expires_at TEXT, used_at TEXT NULL)');
    $db->exec('CREATE TABLE auth_sessions (id INTEGER PRIMARY KEY, expires_at TEXT, revoked_at TEXT NULL)');
    $db->exec('CREATE TABLE admin_sessions (id INTEGER PRIMARY KEY, expires_at TEXT, revoked_at TEXT NULL)');
    $db->exec('CREATE TABLE crash_reports (id INTEGER PRIMARY KEY, last_seen_at TEXT)');
    $db->exec('CREATE TABLE dm_media_uploads (filename TEXT PRIMARY KEY, message_id INT NULL, created_at TEXT)');
    $db->exec('CREATE TABLE security_audit_logs (id INTEGER PRIMARY KEY, created_at TEXT)');
    $db->exec('CREATE TABLE ledger_transactions (id INTEGER PRIMARY KEY)');
    $db->exec('INSERT INTO ledger_transactions VALUES (1), (2)');

    $now = strtotime('2026-12-19 00:00:00 UTC');
    $ts = static fn(int $daysAgo): string => gmdate('Y-m-d H:i:s', $now - ($daysAgo * 86400));

    $db->prepare('INSERT INTO rate_limits VALUES (?,?,?,1),(?,?,?,1),(?,?,?,1)')
        ->execute(['otp', 's1', $ts(2), 'otp', 's2', $ts(3), 'otp', 'fresh', $ts(0)]);
    $db->prepare('INSERT INTO password_reset_tokens VALUES (1, ?, NULL), (2, ?, ?), (3, ?, NULL)')
        ->execute([$ts(31), $ts(-1), $ts(35), $ts(5)]);
    $db->prepare('INSERT INTO auth_sessions VALUES (1, ?, NULL), (2, ?, ?), (3, ?, NULL)')
        ->execute([$ts(61), $ts(-10), $ts(65), $ts(-10)]);
    $db->prepare('INSERT INTO admin_sessions VALUES (1, ?, NULL), (2, ?, NULL)')
        ->execute([$ts(31), $ts(-5)]);
    $db->prepare('INSERT INTO crash_reports VALUES (1, ?), (2, ?)')
        ->execute([$ts(91), $ts(20)]);
    $db->prepare('INSERT INTO security_audit_logs VALUES (1, ?), (2, ?)')
        ->execute([$ts(731), $ts(100)]);

    // SD-4: lead_addresses (30d on CANCELLED/EXPIRED) + Class B deleted_job_records (1095d)
    $db->prepare('INSERT INTO users VALUES (1, ?), (2, NULL)')->execute([$ts(1200)]);
    $db->prepare('INSERT INTO leads VALUES (10, "CANCELLED", ?, NULL, ""), (11, "OPEN_FOR_OFFERS", ?, NULL, ""), (12, "COMPLETED", ?, "JOB-OLD", "Eski talep metni"), (13, "COMPLETED", ?, "JOB-NEW", "Yeni talep metni")')
        ->execute([$ts(35), $ts(60), $ts(1100), $ts(100)]);
    $db->exec('INSERT INTO lead_addresses VALUES (10, "Eski iptal adresi"), (11, "Açık talep adresi")');
    $db->prepare('INSERT INTO service_requests VALUES
        (100, "JOB-OLD", 1, 2, "Eski İş", "Eski açıklama", 50000, "CUSTOMER_APPROVED_RELEASED", ?),
        (101, "JOB-NEW", 1, 2, "Taze İş", "Taze açıklama", 60000, "CUSTOMER_APPROVED_RELEASED", ?),
        (102, "JOB-LIVE", 2, NULL, "Canlı Kullanıcı", "Kalsın", 70000, "CUSTOMER_APPROVED_RELEASED", ?)')
        ->execute([$ts(1100), $ts(100), $ts(1200)]);

    $tmp = sys_get_temp_dir() . '/ustanomi_ret_' . bin2hex(random_bytes(6));
    mkdir($tmp . '/dm', 0750, true);
    mkdir($tmp . '/documents', 0750, true);
    mkdir($tmp . '/' . USTANOMI_REMOVED_DIR . '/stories', 0750, true);
    mkdir($tmp . '/outside', 0750, true);

    $oldDocFn = str_repeat('d', 32) . '.jpg';
    $freshDocFn = str_repeat('e', 32) . '.jpg';
    file_put_contents($tmp . '/documents/' . $oldDocFn, 'old-evidence');
    file_put_contents($tmp . '/documents/' . $freshDocFn, 'fresh-evidence');
    $db->prepare('INSERT INTO uploaded_documents VALUES (1, 100, 12, "AFTER_PHOTO", ?), (2, 101, 13, "AFTER_PHOTO", ?)')
        ->execute([$oldDocFn, $freshDocFn]);

    $orphanOldFn = str_repeat('a', 32) . '.jpg';
    $orphanFreshFn = str_repeat('b', 32) . '.jpg';
    $attachedOldFn = str_repeat('c', 32) . '.jpg';
    file_put_contents($tmp . '/dm/' . $orphanOldFn, 'old');
    file_put_contents($tmp . '/dm/' . $orphanFreshFn, 'fresh');
    file_put_contents($tmp . '/dm/' . $attachedOldFn, 'attached');
    $db->prepare('INSERT INTO dm_media_uploads VALUES (?, NULL, ?), (?, NULL, ?), (?, 99, ?)')
        ->execute([$orphanOldFn, $ts(2), $orphanFreshFn, $ts(0), $attachedOldFn, $ts(100)]);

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
        $dry = retention_purge($db, $tmp, false, $now, 1);
        check('dry-run counts all 10 expired classes without deleting',
            !$dry['apply']
            && $dry['counts'] === [
                'security_audit_logs'   => 1,
                'admin_sessions'        => 1,
                'auth_sessions'         => 2,
                'password_reset_tokens' => 2,
                'rate_limits'           => 2,
                'crash_reports'         => 1,
                'dm_media_orphans'      => 1,
                'quarantine_media'      => 1,
                'lead_addresses'        => 1,
                'deleted_job_records'   => 1,
            ]
            && $dry['total'] === 13
            && file_exists($tmp . '/documents/' . $oldDocFn)
            && (int)$db->query('SELECT COUNT(*) FROM lead_addresses')->fetchColumn() === 2);

        $app = retention_purge($db, $tmp, true, $now, 1);
        check('apply deletes exact expired counts across batches',
            $app['apply'] && $app['counts'] === $dry['counts'] && $app['total'] === 13);

        check('SD-4 lead_addresses purged only on aged CANCELLED/EXPIRED lead',
            (int)$db->query('SELECT COUNT(*) FROM lead_addresses WHERE lead_id = 10')->fetchColumn() === 0
            && (int)$db->query('SELECT COUNT(*) FROM lead_addresses WHERE lead_id = 11')->fetchColumn() === 1);

        check('SD-4 Class B blanks text & removes evidence file while preserving service_requests row and amounts',
            (int)$db->query('SELECT COUNT(*) FROM service_requests WHERE id = 100')->fetchColumn() === 1
            && (int)$db->query('SELECT agreed_amount_cents FROM service_requests WHERE id = 100')->fetchColumn() === 50000
            && $db->query('SELECT title FROM service_requests WHERE id = 100')->fetchColumn() === ''
            && $db->query('SELECT description FROM service_requests WHERE id = 100')->fetchColumn() === ''
            && $db->query('SELECT details FROM leads WHERE id = 12')->fetchColumn() === ''
            && !file_exists($tmp . '/documents/' . $oldDocFn)
            && $db->query('SELECT title FROM service_requests WHERE id = 101')->fetchColumn() === 'Taze İş'
            && file_exists($tmp . '/documents/' . $freshDocFn)
            && $db->query('SELECT title FROM service_requests WHERE id = 102')->fetchColumn() === 'Canlı Kullanıcı');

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
