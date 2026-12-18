<?php
declare(strict_types=1);

/**
 * Automated KVKK retention & purge engine (N03-SAKLAMA S-4 / O5).
 *
 * Purges ONLY transient operational logs, expired tokens/sessions, crash traces,
 * orphan DM media, and aged files in uploads/_removed/. Financial ledgers,
 * escrow records, service orders, consent logs, and immutable admin audits are
 * NEVER touched (see RETENTION_PROTECTED_TABLES).
 */

require_once __DIR__ . '/media-quarantine.php';

const RETENTION_DAYS = [
    'rate_limits'           => 7,
    'password_reset_tokens' => 30,
    'auth_sessions'         => 90,
    'admin_sessions'        => 90,
    'crash_reports'         => 90,
    'dm_media_orphans'      => 7,
    'security_audit_logs'   => 730,
    'quarantine_media'      => 30,
];

/** Contract invariant: these tables must never be pruned by automated retention. */
const RETENTION_PROTECTED_TABLES = [
    'ledger_transactions',
    'escrow_transactions',
    'service_requests',
    'users',
    'user_consents',
    'admin_audit_log',
    'checkout_agreements',
    'payout_batches',
    'payout_settlements',
];

function retention_cutoff_sql(int $now, int $days): string
{
    return gmdate('Y-m-d H:i:s', $now - ($days * 86400));
}

function retention_real_prefix(string $path): ?string
{
    $real = realpath($path);
    if ($real === false) {
        return null;
    }
    return rtrim(str_replace('\\', '/', $real), '/');
}

/**
 * Batch-deletes integer-id rows matching $whereSql (uses ? positional cutoffs).
 */
function retention_purge_id_table(
    PDO $pdo,
    string $table,
    string $whereSql,
    string $cutoff,
    bool $apply,
    int $batchSize
): int {
    $params = array_fill(0, substr_count($whereSql, '?'), $cutoff);
    if (!$apply) {
        $q = $pdo->prepare("SELECT COUNT(*) FROM $table WHERE $whereSql");
        $q->execute($params);
        return (int)$q->fetchColumn();
    }

    $total = 0;
    $sel = $pdo->prepare("SELECT id FROM $table WHERE $whereSql ORDER BY id ASC LIMIT $batchSize");
    $del = $pdo->prepare("DELETE FROM $table WHERE id = :id");
    while (true) {
        $sel->execute($params);
        $ids = array_map('intval', $sel->fetchAll(PDO::FETCH_COLUMN));
        if ($ids === []) {
            break;
        }
        $pdo->beginTransaction();
        try {
            foreach ($ids as $id) {
                $del->execute([':id' => $id]);
                $total += $del->rowCount();
            }
            $pdo->commit();
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $e;
        }
        if (count($ids) < $batchSize) {
            break;
        }
    }
    return $total;
}

/**
 * Purges expired rows from rate_limits using its composite primary key.
 */
function retention_purge_rate_limits(PDO $pdo, string $cutoff, bool $apply, int $batchSize): int
{
    if (!$apply) {
        $q = $pdo->prepare('SELECT COUNT(*) FROM rate_limits WHERE window_start < :cutoff');
        $q->execute([':cutoff' => $cutoff]);
        return (int)$q->fetchColumn();
    }

    $total = 0;
    $sel = $pdo->prepare("SELECT bucket, subject, window_start FROM rate_limits WHERE window_start < :cutoff LIMIT $batchSize");
    $del = $pdo->prepare('DELETE FROM rate_limits WHERE bucket = :b AND subject = :s AND window_start = :w');
    while (true) {
        $sel->execute([':cutoff' => $cutoff]);
        $rows = $sel->fetchAll();
        if ($rows === []) {
            break;
        }
        $pdo->beginTransaction();
        try {
            foreach ($rows as $row) {
                $del->execute([
                    ':b' => (string)$row['bucket'],
                    ':s' => (string)$row['subject'],
                    ':w' => (string)$row['window_start'],
                ]);
                $total += $del->rowCount();
            }
            $pdo->commit();
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $e;
        }
        if (count($rows) < $batchSize) {
            break;
        }
    }
    return $total;
}

/**
 * Removes orphan dm_media_uploads (message_id IS NULL) and their disk blobs under uploads/dm/.
 */
function retention_purge_dm_orphans(PDO $pdo, string $uploadRoot, string $cutoff, bool $apply, int $batchSize): int
{
    $where = 'message_id IS NULL AND created_at < :cutoff';
    if (!$apply) {
        $q = $pdo->prepare("SELECT COUNT(*) FROM dm_media_uploads WHERE $where");
        $q->execute([':cutoff' => $cutoff]);
        return (int)$q->fetchColumn();
    }

    $dmRoot = retention_real_prefix($uploadRoot . '/dm');
    $total = 0;
    $sel = $pdo->prepare("SELECT filename FROM dm_media_uploads WHERE $where ORDER BY created_at ASC LIMIT $batchSize");
    $del = $pdo->prepare('DELETE FROM dm_media_uploads WHERE filename = :fn AND message_id IS NULL');
    while (true) {
        $sel->execute([':cutoff' => $cutoff]);
        $names = $sel->fetchAll(PDO::FETCH_COLUMN);
        if ($names === []) {
            break;
        }
        $removed = [];
        $pdo->beginTransaction();
        try {
            foreach ($names as $fn) {
                $fn = (string)$fn;
                $del->execute([':fn' => $fn]);
                if ($del->rowCount() > 0) {
                    $total++;
                    $removed[] = $fn;
                }
            }
            $pdo->commit();
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $e;
        }

        if ($dmRoot !== null) {
            foreach ($removed as $fn) {
                if (preg_match('#^[a-f0-9]{32}\.[a-z0-9]{2,4}$#D', $fn) !== 1) {
                    continue;
                }
                $candidate = $uploadRoot . '/dm/' . $fn;
                if (is_link($candidate) || !is_file($candidate)) {
                    continue;
                }
                $realFile = retention_real_prefix($candidate);
                if ($realFile !== null && str_starts_with($realFile, $dmRoot . '/')) {
                    @unlink($candidate);
                }
            }
        }
        if (count($names) < $batchSize) {
            break;
        }
    }
    return $total;
}

/**
 * Walks uploads/_removed/ (never following symlinks) and counts/unlinks files older than cutoffTs.
 */
function retention_walk_quarantine(string $dir, string $rootPrefix, int $cutoffTs, bool $apply, bool $isRoot): array
{
    $count = 0;
    $remaining = 0;
    $entries = @scandir($dir);
    if ($entries === false) {
        return ['deleted' => 0, 'empty' => false];
    }
    foreach ($entries as $name) {
        if ($name === '.' || $name === '..') {
            continue;
        }
        $full = $dir . '/' . $name;
        if (is_link($full)) {
            $remaining++;
            continue;
        }
        $real = retention_real_prefix($full);
        if ($real === null || !str_starts_with($real, $rootPrefix . '/')) {
            $remaining++;
            continue;
        }
        if (is_dir($full)) {
            $sub = retention_walk_quarantine($full, $rootPrefix, $cutoffTs, $apply, false);
            $count += $sub['deleted'];
            if ($sub['empty']) {
                if ($apply) {
                    @rmdir($full);
                }
            } else {
                $remaining++;
            }
        } elseif (is_file($full)) {
            $mtime = @filemtime($full);
            if ($mtime !== false && $mtime < $cutoffTs) {
                $count++;
                if ($apply) {
                    if (!@unlink($full)) {
                        $remaining++;
                    }
                } else {
                    $remaining++;
                }
            } else {
                $remaining++;
            }
        } else {
            $remaining++;
        }
    }
    return ['deleted' => $count, 'empty' => !$isRoot && $remaining === 0];
}

function retention_purge_quarantine(string $uploadRoot, int $cutoffTs, bool $apply): int
{
    $quarantineDir = $uploadRoot . '/' . USTANOMI_REMOVED_DIR;
    if (is_link($quarantineDir) || !is_dir($quarantineDir)) {
        return 0;
    }
    $rootPrefix = retention_real_prefix($quarantineDir);
    if ($rootPrefix === null) {
        return 0;
    }
    return retention_walk_quarantine($quarantineDir, $rootPrefix, $cutoffTs, $apply, true)['deleted'];
}

/**
 * Runs or dry-runs all S-4 retention classes.
 *
 * @return array{apply:bool, counts:array<string,int>, total:int}
 */
function retention_purge(PDO $pdo, string $uploadRoot, bool $apply = false, ?int $now = null, int $batchSize = 500): array
{
    $nowTs = $now ?? time();
    $batch = max(1, min(5000, $batchSize));

    $counts = [
        'rate_limits' => retention_purge_rate_limits(
            $pdo,
            retention_cutoff_sql($nowTs, RETENTION_DAYS['rate_limits']),
            $apply,
            $batch
        ),
        'password_reset_tokens' => retention_purge_id_table(
            $pdo,
            'password_reset_tokens',
            'expires_at < ? OR (used_at IS NOT NULL AND used_at < ?)',
            retention_cutoff_sql($nowTs, RETENTION_DAYS['password_reset_tokens']),
            $apply,
            $batch
        ),
        'auth_sessions' => retention_purge_id_table(
            $pdo,
            'auth_sessions',
            'expires_at < ? OR (revoked_at IS NOT NULL AND revoked_at < ?)',
            retention_cutoff_sql($nowTs, RETENTION_DAYS['auth_sessions']),
            $apply,
            $batch
        ),
        'admin_sessions' => retention_purge_id_table(
            $pdo,
            'admin_sessions',
            'expires_at < ? OR (revoked_at IS NOT NULL AND revoked_at < ?)',
            retention_cutoff_sql($nowTs, RETENTION_DAYS['admin_sessions']),
            $apply,
            $batch
        ),
        'crash_reports' => retention_purge_id_table(
            $pdo,
            'crash_reports',
            'last_seen_at < ?',
            retention_cutoff_sql($nowTs, RETENTION_DAYS['crash_reports']),
            $apply,
            $batch
        ),
        'dm_media_orphans' => retention_purge_dm_orphans(
            $pdo,
            $uploadRoot,
            retention_cutoff_sql($nowTs, RETENTION_DAYS['dm_media_orphans']),
            $apply,
            $batch
        ),
        'security_audit_logs' => retention_purge_id_table(
            $pdo,
            'security_audit_logs',
            'created_at < ?',
            retention_cutoff_sql($nowTs, RETENTION_DAYS['security_audit_logs']),
            $apply,
            $batch
        ),
        'quarantine_media' => retention_purge_quarantine(
            $uploadRoot,
            $nowTs - (RETENTION_DAYS['quarantine_media'] * 86400),
            $apply
        ),
    ];

    return [
        'apply'  => $apply,
        'counts' => $counts,
        'total'  => array_sum($counts),
    ];
}
