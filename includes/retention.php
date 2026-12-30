<?php
declare(strict_types=1);

/**
 * Automated KVKK retention & purge engine (N03-SAKLAMA S-4 / O5 / SD-1 / SD-4).
 *
 * Purges expired transient logs/tokens/sessions, orphan DM media, aged files
 * under uploads/_removed/ (measured from quarantine touch time, SD-5), stale
 * lead_addresses on CANCELLED/EXPIRED leads, and Class B text/evidence for
 * closed orders belonging to deleted users after RETENTION_JOB_RECORD_DAYS.
 *
 * Never deletes rows from RETENTION_PROTECTED_TABLES (ledger_transactions,
 * escrow_transactions, service_requests, users, user_consents, etc.).
 *
 * ND-3 (Sami Bey kararı, 19.12.2026 — iki taraf da): Müşteri veya ustadan
 * herhangi biri silinmişse 1095 gün (RETENTION_JOB_RECORD_DAYS) sonunda işin
 * iki tarafa ait metni ve kanıt dosyaları boşaltılır; mali/fatura satırları
 * korunur. 1095 günlük süre ve aydınlatma metnine yansıması hukukçu (H8)
 * teyidine bağlıdır.
 */

require_once __DIR__ . '/media-quarantine.php';

const RETENTION_JOB_RECORD_DAYS = 1095;

const RETENTION_DAYS = [
    'security_audit_logs'   => 730,
    'admin_sessions'        => 30,
    'auth_sessions'         => 60,
    'password_reset_tokens' => 30,
    'rate_limits'           => 1,
    'crash_reports'         => 90,
    'dm_media_orphans'      => 1,
    'quarantine_media'      => 30,
    'lead_addresses'        => 30,
    'deleted_job_records'   => RETENTION_JOB_RECORD_DAYS,
];

/** Contract invariant: automated retention never deletes rows from these tables. */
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

const RETENTION_CLASS_B_DOC_CATEGORIES = [
    'LEAD_PHOTO',
    'SITE_PHOTO',
    'DAMAGE_REPORT',
    'BEFORE_PHOTO',
    'AFTER_PHOTO',
    'WET_SIGNATURE',
    'CARGO_WAYBILL',
];

/** Resolved uploads root matching runtime-environment.php (SD-1). */
function retention_uploads_root(): string
{
    $configured = trim((string)(getenv('USTANOMI_UPLOAD_ROOT') ?: ''));
    return $configured !== '' ? rtrim($configured, '/\\') : dirname(__DIR__) . '/uploads';
}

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

function retention_unlink_safe(string $uploadRoot, string $subdir, string $filename): bool
{
    if (preg_match('#^[a-f0-9]{32}\.[a-z0-9]{2,4}$#D', $filename) !== 1) {
        return false;
    }
    $baseReal = retention_real_prefix($uploadRoot . '/' . $subdir);
    if ($baseReal === null) {
        return false;
    }
    $candidate = $uploadRoot . '/' . $subdir . '/' . $filename;
    if (is_link($candidate) || !is_file($candidate)) {
        return false;
    }
    $fileReal = retention_real_prefix($candidate);
    if ($fileReal === null || !str_starts_with($fileReal, $baseReal . '/')) {
        return false;
    }
    return @unlink($candidate);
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
        $q = $pdo->prepare('SELECT COUNT(*) FROM rate_limits WHERE window_start < ?');
        $q->execute([$cutoff]);
        return (int)$q->fetchColumn();
    }

    $total = 0;
    $sel = $pdo->prepare("SELECT bucket, subject, window_start FROM rate_limits WHERE window_start < ? LIMIT $batchSize");
    $del = $pdo->prepare('DELETE FROM rate_limits WHERE bucket = :b AND subject = :s AND window_start = :w');
    while (true) {
        $sel->execute([$cutoff]);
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
    $where = 'message_id IS NULL AND created_at < ?';
    if (!$apply) {
        $q = $pdo->prepare("SELECT COUNT(*) FROM dm_media_uploads WHERE $where");
        $q->execute([$cutoff]);
        return (int)$q->fetchColumn();
    }

    $total = 0;
    $sel = $pdo->prepare("SELECT filename FROM dm_media_uploads WHERE $where ORDER BY created_at ASC LIMIT $batchSize");
    $del = $pdo->prepare('DELETE FROM dm_media_uploads WHERE filename = :fn AND message_id IS NULL');
    while (true) {
        $sel->execute([$cutoff]);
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
        foreach ($removed as $fn) {
            retention_unlink_safe($uploadRoot, 'dm', $fn);
        }
        if (count($names) < $batchSize) {
            break;
        }
    }
    return $total;
}

/**
 * Safety net (SD-4): removes lead_addresses for CANCELLED/EXPIRED leads older than 30 days.
 */
function retention_purge_lead_addresses(PDO $pdo, string $cutoff, bool $apply, int $batchSize): int
{
    $joinSql = "FROM lead_addresses la
                JOIN leads l ON l.id = la.lead_id
                WHERE l.state IN ('CANCELLED', 'EXPIRED') AND l.updated_at < ?";
    if (!$apply) {
        $q = $pdo->prepare("SELECT COUNT(*) $joinSql");
        $q->execute([$cutoff]);
        return (int)$q->fetchColumn();
    }

    $total = 0;
    $sel = $pdo->prepare("SELECT la.lead_id $joinSql ORDER BY la.lead_id ASC LIMIT $batchSize");
    $del = $pdo->prepare('DELETE FROM lead_addresses WHERE lead_id = :lid');
    while (true) {
        $sel->execute([$cutoff]);
        $ids = array_map('intval', $sel->fetchAll(PDO::FETCH_COLUMN));
        if ($ids === []) {
            break;
        }
        $pdo->beginTransaction();
        try {
            foreach ($ids as $lid) {
                $del->execute([':lid' => $lid]);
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
 * Class B retention (S-3 / SD-4, 1095 days): for closed service_requests where
 * customer or master was deleted, blanks text columns and removes Class B
 * uploaded_documents rows + disk blobs while keeping service_requests & amounts intact.
 */
function retention_purge_deleted_job_records(PDO $pdo, string $uploadRoot, string $cutoff, bool $apply, int $batchSize): int
{
    $catList = "'" . implode("','", RETENTION_CLASS_B_DOC_CATEGORIES) . "'";
    $candidateSql = "FROM service_requests r
        LEFT JOIN users cu ON cu.id = r.customer_id
        LEFT JOIN users ma ON ma.id = r.master_id
        WHERE r.escrow_status IN ('CUSTOMER_APPROVED_RELEASED', 'REFUNDED', 'PAYMENT_FAILED')
          AND r.updated_at < ?
          AND (cu.deleted_at IS NOT NULL OR ma.deleted_at IS NOT NULL)
          AND (
            r.title <> '' OR r.description <> ''
            OR EXISTS (SELECT 1 FROM leads l WHERE l.assigned_job_id = r.request_code AND l.details <> '')
            OR EXISTS (
              SELECT 1 FROM uploaded_documents d
              WHERE d.doc_category IN ($catList)
                AND (
                  d.service_request_id = r.id
                  OR EXISTS (SELECT 1 FROM leads l2 WHERE l2.id = d.lead_id AND l2.assigned_job_id = r.request_code)
                )
            )
          )";

    if (!$apply) {
        $q = $pdo->prepare("SELECT COUNT(*) $candidateSql");
        $q->execute([$cutoff]);
        return (int)$q->fetchColumn();
    }

    $total = 0;
    $sel = $pdo->prepare("SELECT r.id, r.request_code $candidateSql ORDER BY r.id ASC LIMIT $batchSize");
    $blankJob = $pdo->prepare("UPDATE service_requests SET title = '', description = '' WHERE id = :id");
    $blankLead = $pdo->prepare("UPDATE leads SET details = '' WHERE assigned_job_id = :code AND details <> ''");
    $selDocs = $pdo->prepare(
        "SELECT id, stored_filename FROM uploaded_documents
         WHERE doc_category IN ($catList)
           AND (
             service_request_id = :rid
             OR EXISTS (SELECT 1 FROM leads l2 WHERE l2.id = uploaded_documents.lead_id AND l2.assigned_job_id = :code)
           )"
    );
    $delDoc = $pdo->prepare('DELETE FROM uploaded_documents WHERE id = :id');

    while (true) {
        $sel->execute([$cutoff]);
        $rows = $sel->fetchAll();
        if ($rows === []) {
            break;
        }
        $filesToRemove = [];
        $pdo->beginTransaction();
        try {
            foreach ($rows as $row) {
                $rid = (int)$row['id'];
                $code = (string)$row['request_code'];
                $selDocs->execute([':rid' => $rid, ':code' => $code]);
                foreach ($selDocs->fetchAll() as $doc) {
                    $delDoc->execute([':id' => (int)$doc['id']]);
                    if ($delDoc->rowCount() > 0) {
                        $filesToRemove[] = (string)$doc['stored_filename'];
                    }
                }
                $blankLead->execute([':code' => $code]);
                $blankJob->execute([':id' => $rid]);
                $total++;
            }
            $pdo->commit();
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $e;
        }
        foreach ($filesToRemove as $fn) {
            retention_unlink_safe($uploadRoot, 'documents', $fn);
        }
        if (count($rows) < $batchSize) {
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
function retention_purge(PDO $pdo, string $uploadRoot, bool $apply = false, ?int $now = null, int $batchSize = 5000): array
{
    $nowTs = $now ?? time();
    $batch = max(1, min(5000, $batchSize));

    $counts = [
        'security_audit_logs' => retention_purge_id_table(
            $pdo,
            'security_audit_logs',
            'created_at < ?',
            retention_cutoff_sql($nowTs, RETENTION_DAYS['security_audit_logs']),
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
        'auth_sessions' => retention_purge_id_table(
            $pdo,
            'auth_sessions',
            'expires_at < ? OR (revoked_at IS NOT NULL AND revoked_at < ?)',
            retention_cutoff_sql($nowTs, RETENTION_DAYS['auth_sessions']),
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
        'rate_limits' => retention_purge_rate_limits(
            $pdo,
            retention_cutoff_sql($nowTs, RETENTION_DAYS['rate_limits']),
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
        'quarantine_media' => retention_purge_quarantine(
            $uploadRoot,
            $nowTs - (RETENTION_DAYS['quarantine_media'] * 86400),
            $apply
        ),
        'lead_addresses' => retention_purge_lead_addresses(
            $pdo,
            retention_cutoff_sql($nowTs, RETENTION_DAYS['lead_addresses']),
            $apply,
            $batch
        ),
        'deleted_job_records' => retention_purge_deleted_job_records(
            $pdo,
            $uploadRoot,
            retention_cutoff_sql($nowTs, RETENTION_DAYS['deleted_job_records']),
            $apply,
            $batch
        ),
    ];

    return [
        'apply'  => $apply,
        'counts' => $counts,
        'total'  => array_sum($counts),
    ];
}
