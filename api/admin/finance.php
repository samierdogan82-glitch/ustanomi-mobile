<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/admin-settlements.php';
require_once __DIR__ . '/../../includes/finance-reviews.php';
require_once __DIR__ . '/../../includes/payments/paytr_amounts.php';
require_once __DIR__ . '/../../includes/bank-eligibility.php';
require_once __DIR__ . '/../../includes/notifications.php';

admin_endpoint_headers();
$method  = admin_method();
$payload = $method === 'POST' ? read_json_body() : [];
$action  = admin_action($payload);
$pdo     = db();

/**
 * Released escrow transactions that are not yet in a payout batch, with the fee version
 * that was in force when the job was created (never the current rate).
 * @return list<array<string, mixed>>
 */
function admin_payable_rows(PDO $pdo, bool $forUpdate = false): array {
    // A dispute decision's own split wins (partial settlement: part was refunded).
    $sql = "SELECT t.id AS tx_id, t.amount_cents, t.created_at AS tx_created_at, r.id AS request_id, r.request_code,
                   r.customer_id, r.master_id, r.created_at AS request_created_at, u.full_name AS master_name,
                   COALESCE(d.pro_payout_kurus,l.sub_merchant_share_kurus) AS dec_pro,
                   COALESCE(d.platform_fee_kurus,l.platform_commission_kurus) AS dec_fee,
                   s.bank_net_kurus,s.withheld_kurus,s.provider_fee_kurus,s.tax_status
            FROM escrow_transactions t
            JOIN service_requests r ON r.id = t.service_request_id
            LEFT JOIN users u ON u.id = r.master_id
            LEFT JOIN escrow_dispute_decisions d ON d.service_request_id = r.id
            LEFT JOIN ledger_transactions l ON l.escrow_tx_id = t.id
            LEFT JOIN payout_settlements s ON s.tx_id = t.id AND s.voided_at IS NULL AND s.master_id = r.master_id
            LEFT JOIN payment_chargebacks c ON c.tx_id=t.id
            WHERE t.status = 'RELEASED_TO_MASTER' AND t.payout_batch_id IS NULL AND (c.status IS NULL OR c.status='REJECTED')
            ORDER BY t.id ASC LIMIT 1000" . ($forUpdate ? ' FOR UPDATE' : '');
    $stmt = $pdo->prepare($sql);
    $stmt->execute();
    $rows = [];
    foreach ($stmt->fetchAll() as $r) {
        $split = payout_payable_split(
            (int)$r['amount_cents'],
            admin_escrow_fee_bps_at((string)$r['request_created_at']),
            $r['dec_pro'] !== null ? (int)$r['dec_pro'] : null,
            $r['dec_fee'] !== null ? (int)$r['dec_fee'] : null,
        );
        $rows[] = [
            'tx_id'              => (int)$r['tx_id'],
            'job_id'             => (int)$r['request_id'],
            'bank_net_kurus'     => $r['bank_net_kurus'] === null ? null : (int)$r['bank_net_kurus'],
            'withheld_kurus'     => $r['withheld_kurus'] === null ? null : (int)$r['withheld_kurus'],
            'provider_fee_kurus' => $r['provider_fee_kurus'] === null ? null : (int)$r['provider_fee_kurus'],
            'tax_status'         => $r['tax_status'],
            'request_code'       => (string)$r['request_code'],
            'customer_id'        => (int)$r['customer_id'],
            'master_id'          => $r['master_id'] !== null ? (int)$r['master_id'] : null,
            'master_name'        => (string)($r['master_name'] ?? ''),
        ] + $split;
    }
    return $rows;
}

function admin_commission_report(PDO $pdo): array {
    $stmt = $pdo->prepare(
        "SELECT DATE_FORMAT(l.created_at, '%Y-%m') AS month, 'ESCROW' AS source,
                SUM(IF(l.escrow_status='IADE_EDILDI',0,l.total_amount_kurus-COALESCE(d.customer_refund_kurus,0))) AS gross_kurus,
                SUM(IF(l.escrow_status='IADE_EDILDI',0,COALESCE(d.platform_fee_kurus,l.platform_commission_kurus))) AS fee_kurus,
                SUM(IF(l.escrow_status='IADE_EDILDI',0,COALESCE(d.pro_payout_kurus,l.sub_merchant_share_kurus))) AS net_kurus
         FROM ledger_transactions l LEFT JOIN escrow_transactions t ON t.id=l.escrow_tx_id
         LEFT JOIN escrow_dispute_decisions d ON d.service_request_id=t.service_request_id
         GROUP BY month
         UNION ALL
         SELECT DATE_FORMAT(created_at, '%Y-%m') AS month, 'LIVE_GIFT' AS source,
                SUM(gross_amount_kurus), SUM(platform_fee_kurus), SUM(creator_net_kurus)
         FROM live_gift_transactions GROUP BY month
         ORDER BY month DESC, source ASC"
    );
    $stmt->execute();
    return array_map(static fn(array $r): array => [
        'month'       => (string)$r['month'],
        'source'      => (string)$r['source'],
        'gross_kurus' => (int)$r['gross_kurus'],
        'fee_kurus'   => (int)$r['fee_kurus'],
        'net_kurus'   => (int)$r['net_kurus'],
    ], $stmt->fetchAll());
}

if ($method === 'GET') {
    if ($action === 'finance_job') {
        require_admin_permission('finance.view');
        try {
            $job = finance_job($pdo, (int)($_GET['job_id'] ?? 0));
            json_response(['success'=>true,'job'=>$job]);
        } catch (DomainException $e) {
            json_response(['success'=>false,'error'=>$e->getMessage()], 409);
        }
    }
    if ($action === 'reviews') {
        require_admin_permission('finance.view');
        $stmt = $pdo->query(
            "SELECT r.id, r.kind, r.target_id, r.proposal, r.reason, r.status,
                    r.requested_at, r.decided_at, req.full_name AS requested_by_name, decu.full_name AS decided_by_name
             FROM finance_reviews r
             JOIN admin_users req ON req.id = r.requested_by
             LEFT JOIN admin_users decu ON decu.id = r.decided_by
             WHERE r.kind <> 'fee_change'
             ORDER BY r.id DESC LIMIT 200"
        );
        json_response(['success' => true, 'rows' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
    }
    if ($action === 'payouts') {
        require_admin_permission('finance.view');
        $batches = $pdo->prepare(
            'SELECT b.id, b.batch_code, b.status, b.items_count, b.gross_kurus, b.pro_net_kurus, b.bank_net_kurus, b.platform_fee_kurus, b.created_at,
                    c.full_name AS created_by, a.full_name AS approved_by, b.approved_at, b.paid_at, b.bank_reference,
                    b.first_download_by, b.first_download_at, b.last_download_by, b.download_count
             FROM payout_batches b
             JOIN admin_users c ON c.id = b.created_by_admin_id
             LEFT JOIN admin_users a ON a.id = b.approved_by_admin_id
             ORDER BY b.id DESC LIMIT 100'
        );
        $batches->execute();
        $open = $pdo->query("SELECT t.service_request_id AS job_id, c.claimed_kurus, c.owner_id
            FROM payment_chargebacks c JOIN escrow_transactions t ON t.id=c.tx_id
            WHERE c.status='OPEN' ORDER BY c.opened_at, c.tx_id LIMIT 200");
        json_response(['success' => true, 'payable' => admin_payable_rows($pdo), 'batches' => $batches->fetchAll(),
            'open_chargebacks'=>$open->fetchAll(PDO::FETCH_ASSOC)]);
    }

    if ($action === 'commission') {
        require_admin_permission('finance.view');
        json_response(['success' => true, 'rows' => admin_commission_report($pdo)]);
    }

    if ($action === 'efatura') {
        require_admin_permission('finance.view');
        $summary = $pdo->prepare('SELECT efatura_status, COUNT(*) AS cnt, COALESCE(SUM(amount_cents),0) AS gross_kurus FROM escrow_transactions GROUP BY efatura_status');
        $summary->execute();
        $failed = $pdo->prepare(
            "SELECT t.id, r.request_code, t.amount_cents, t.efatura_status, t.efatura_uuid, t.updated_at
             FROM escrow_transactions t JOIN service_requests r ON r.id = t.service_request_id
             WHERE t.efatura_status IN ('FAILED', 'QUEUED') ORDER BY t.updated_at DESC LIMIT 200"
        );
        $failed->execute();
        json_response(['success' => true, 'summary' => $summary->fetchAll(), 'attention' => $failed->fetchAll()]);
    }

    // Bank transfer file for an APPROVED batch (GET supported for existing callers; POST accepts CSRF + JSON reason).
    if ($action === 'payout_bank_file') {
        $admin = require_admin_permission('finance.payout_approve');
        $batchId = (int)($_GET['batch_id'] ?? 0);
        $reason = trim((string)($_GET['reason'] ?? ''));
        $ownTransaction = !$pdo->inTransaction();
        if ($ownTransaction) {
            $pdo->beginTransaction();
        }
        try {
            $bs = $pdo->prepare('SELECT id, batch_code, status, items_count, items_json, first_download_by, last_download_by, download_count FROM payout_batches WHERE id = :id LIMIT 1 FOR UPDATE');
            $bs->execute([':id' => $batchId]);
            $batch = $bs->fetch();
            if (!$batch || $batch['status'] !== 'APPROVED') {
                if ($ownTransaction && $pdo->inTransaction()) {
                    $pdo->rollBack();
                }
                json_response(['success' => false, 'error' => 'BATCH_NOT_APPROVED'], 409);
            }
            finance_batch_parties($pdo, $admin, $batchId, (int)$batch['items_count']);
            $dlCount = (int)$batch['download_count'];
            if ($dlCount >= 1) {
                if ((int)$batch['first_download_by'] === (int)$admin['id'] || (int)$batch['last_download_by'] === (int)$admin['id']) {
                    if ($ownTransaction && $pdo->inTransaction()) {
                        $pdo->rollBack();
                    }
                    json_response(['success' => false, 'error' => 'FOUR_EYES_REQUIRED'], 403);
                }
                if (mb_strlen($reason) < 10 || mb_strlen($reason) > 500) {
                    if ($ownTransaction && $pdo->inTransaction()) {
                        $pdo->rollBack();
                    }
                    json_response(['success' => false, 'error' => 'REASON_REQUIRED'], 422);
                }
            }
            $items = json_decode((string)$batch['items_json'], true) ?: [];
            $profiles = eligible_bank_profiles($pdo, $items, $batchId);
            if ($profiles === null) {
                if ($ownTransaction && $pdo->inTransaction()) {
                    $pdo->rollBack();
                }
                json_response(['success' => false, 'error' => 'BANK_PAYOUT_NOT_ELIGIBLE'], 409);
            }
            $file = payout_bank_rows($items, $profiles, static fn(string $blob): string => decrypt_iban($blob), (string)$batch['batch_code']);
            if ($file['missing'] !== []) {
                if ($ownTransaction && $pdo->inTransaction()) {
                    $pdo->rollBack();
                }
                json_response(['success' => false, 'error' => 'PAYOUT_PROFILE_MISSING', 'master_ids' => $file['missing']], 409);
            }
            if ($dlCount === 0) {
                $pdo->prepare('UPDATE payout_batches SET first_download_by = :a, first_download_at = UTC_TIMESTAMP(), last_download_by = :a2, download_count = 1 WHERE id = :id')
                    ->execute([':a' => $admin['id'], ':a2' => $admin['id'], ':id' => $batchId]);
            } else {
                $pdo->prepare('UPDATE payout_batches SET last_download_by = :a, download_count = download_count + 1 WHERE id = :id')
                    ->execute([':a' => $admin['id'], ':id' => $batchId]);
            }
            admin_audit($admin, 'PAYOUT_BANK_FILE_EXPORTED', 'PAYOUT_BATCH', (string)$batchId, null,
                ['batch_code' => $batch['batch_code'], 'transfers' => count($file['rows']), 'net_kurus' => array_sum(array_column($file['rows'], 'kurus')), 'download_count' => $dlCount + 1], $reason);
            if ($ownTransaction) {
                $pdo->commit();
            }
        } catch (DomainException $e) {
            if ($ownTransaction && $pdo->inTransaction()) {
                $pdo->rollBack();
            }
            json_response(['success' => false, 'error' => $e->getMessage()], 409);
        }
        header('Content-Type: text/csv; charset=UTF-8');
        header('Content-Disposition: attachment; filename="ustanomi-banka-' . preg_replace('/[^A-Za-z0-9-]/', '', (string)$batch['batch_code']) . '.csv"');
        header('Cache-Control: no-store');
        echo payout_bank_csv($file['rows']);
        exit;
    }

    if ($action === 'export') {
        $admin = require_admin_permission('finance.export');
        $report = (string)($_GET['report'] ?? 'commission');
        if ($report === 'paytr') {
            $day = (string)($_GET['day'] ?? '');
            try {
                $rows = paytr_daily_amounts($pdo, $day);
            } catch (InvalidArgumentException) {
                json_response(['success'=>false, 'error'=>'INVALID_REPORT_DAY'], 400);
            }
            $name = 'paytr-' . $day;
        } else {
            $rows = $report === 'payable' ? admin_payable_rows($pdo) : admin_commission_report($pdo);
            $name = ($report === 'payable' ? 'hakedis' : 'komisyon') . '-' . gmdate('Ymd');
        }
        admin_audit($admin, 'FINANCE_EXPORTED', 'REPORT', $report, null, ['rows' => count($rows)], '');
        header('Content-Type: text/csv; charset=UTF-8');
        header('Content-Disposition: attachment; filename="ustanomi-' . $name . '.csv"');
        header('Cache-Control: no-store');
        $out = fopen('php://output', 'wb');
        // UTF-8 BOM in the CSV *output* so Excel shows Turkish characters correctly.
        fwrite($out, "\xEF\xBB\xBF");
        if ($rows) {
            fputcsv($out, array_keys($rows[0]), ';');
            foreach ($rows as $row) {
                // Neutralise spreadsheet formula injection.
                fputcsv($out, array_map(static fn($v): string => preg_match('/^[=+\-@]/', (string)$v) ? "'" . $v : (string)$v, $row), ';');
            }
        }
        fclose($out);
        exit;
    }

    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}

if ($method !== 'POST') {
    json_response(['success' => false, 'error' => 'METHOD_NOT_ALLOWED'], 405);
}

if ($action === 'preview_settlement') {
    $admin = require_admin_permission('finance.payout_create');
    require_admin_csrf($admin);
    try {
        $job = finance_job($pdo, (int)($payload['job_id'] ?? 0));
        admin_assert_not_party($admin, [(int)$job['customer_id'],(int)$job['master_id']]);
        if ($job['status'] !== 'RELEASED_TO_MASTER' || $job['payout_batch_id'] !== null || $job['settlement']) {
            throw new DomainException('PAYMENT_NOT_RELEASED');
        }
        $preview = settlement_calculate((int)$job['amount_cents'], $job['refund_kurus'], $job['platform_fee_kurus'], $payload);
        json_response(['success'=>true,'preview'=>$preview]);
    } catch (DomainException $e) {
        json_response(['success'=>false,'error'=>$e->getMessage()], 422);
    }
}

if ($action === 'payout_bank_file') {
    $admin = require_admin_permission('finance.payout_approve');
    require_admin_csrf($admin);
    $batchId = (int)($payload['batch_id'] ?? 0);
    $reason = trim((string)($payload['reason'] ?? ''));
    $pdo->beginTransaction();
    try {
        $bs = $pdo->prepare('SELECT id, batch_code, status, items_count, items_json, first_download_by, last_download_by, download_count FROM payout_batches WHERE id = :id LIMIT 1 FOR UPDATE');
        $bs->execute([':id' => $batchId]);
        $batch = $bs->fetch();
        if (!$batch || $batch['status'] !== 'APPROVED') {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'BATCH_NOT_APPROVED'], 409);
        }
        finance_batch_parties($pdo, $admin, $batchId, (int)$batch['items_count']);
        $dlCount = (int)$batch['download_count'];
        if ($dlCount >= 1) {
            if ((int)$batch['first_download_by'] === (int)$admin['id'] || (int)$batch['last_download_by'] === (int)$admin['id']) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'FOUR_EYES_REQUIRED'], 403);
            }
            if (mb_strlen($reason) < 10 || mb_strlen($reason) > 500) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'REASON_REQUIRED'], 422);
            }
        }
        $items = json_decode((string)$batch['items_json'], true) ?: [];
        $profiles = eligible_bank_profiles($pdo, $items, $batchId);
        if ($profiles === null) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'BANK_PAYOUT_NOT_ELIGIBLE'], 409);
        }
        $file = payout_bank_rows($items, $profiles, static fn(string $blob): string => decrypt_iban($blob), (string)$batch['batch_code']);
        if ($file['missing'] !== []) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'PAYOUT_PROFILE_MISSING', 'master_ids' => $file['missing']], 409);
        }
        if ($dlCount === 0) {
            $pdo->prepare('UPDATE payout_batches SET first_download_by = :a, first_download_at = UTC_TIMESTAMP(), last_download_by = :a2, download_count = 1 WHERE id = :id')
                ->execute([':a' => $admin['id'], ':a2' => $admin['id'], ':id' => $batchId]);
        } else {
            $pdo->prepare('UPDATE payout_batches SET last_download_by = :a, download_count = download_count + 1 WHERE id = :id')
                ->execute([':a' => $admin['id'], ':id' => $batchId]);
        }
        admin_audit($admin, 'PAYOUT_BANK_FILE_EXPORTED', 'PAYOUT_BATCH', (string)$batchId, null,
            ['batch_code' => $batch['batch_code'], 'transfers' => count($file['rows']), 'net_kurus' => array_sum(array_column($file['rows'], 'kurus')), 'download_count' => $dlCount + 1], $reason);
        $pdo->commit();
    } catch (DomainException $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        json_response(['success' => false, 'error' => $e->getMessage()], 409);
    }
    header('Content-Type: text/csv; charset=UTF-8');
    header('Content-Disposition: attachment; filename="ustanomi-banka-' . preg_replace('/[^A-Za-z0-9-]/', '', (string)$batch['batch_code']) . '.csv"');
    header('Cache-Control: no-store');
    echo payout_bank_csv($file['rows']);
    exit;
}

if (in_array($action, ['activate_profile','record_settlement','void_settlement','cancel_batch'], true)) {
    $admin = require_admin_permission('finance.payout_create');
    finance_review_endpoint($pdo, $admin, $payload, false);
}

if (in_array($action, ['approve_review','reject_review'], true)) {
    $admin = require_admin_permission('finance.payout_approve');
    finance_review_endpoint($pdo, $admin, $payload, false);
}

if (in_array($action, ['open_chargeback','close_chargeback'], true)) {
    $admin = require_admin_permission('finance.payout_create');
    require_admin_csrf($admin);
    $key = require_idempotency_key();
    $reason = require_admin_reason($payload);
    try {
        json_response(finance_record_action($pdo,$admin,$action,$payload,$key,$reason));
    } catch (DomainException $e) {
        json_response(['success'=>false,'error'=>$e->getMessage()], 409);
    }
}

if ($action === 'payout_create') {
    $admin = require_admin_permission('finance.payout_create');
    require_admin_csrf($admin);
    $idem = require_idempotency_key();
    $txIds = array_values(array_unique(array_map('intval', is_array($payload['tx_ids'] ?? null) ? $payload['tx_ids'] : [])));
    if ($txIds === [] || count($txIds) > 1000) {
        json_response(['success' => false, 'error' => 'TX_IDS_REQUIRED'], 422);
    }

    $pdo->beginTransaction();
    try {
        admin_bind_money_key($pdo,$admin,$idem,'finance',$payload);
        $dup = $pdo->prepare('SELECT id, batch_code FROM payout_batches WHERE idempotency_key = :k LIMIT 1');
        $dup->execute([':k' => $idem]);
        if ($existing = $dup->fetch()) {
            $pdo->rollBack();
            json_response(['success' => true, 'batch_id' => (int)$existing['id'], 'batch_code' => $existing['batch_code'], 'idempotent_replay' => true]);
        }
        $payable = admin_payable_rows($pdo, true);
        $byId = [];
        foreach ($payable as $p) {
            $byId[$p['tx_id']] = $p;
        }
        $items = [];
        foreach ($txIds as $id) {
            if (!isset($byId[$id])) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'TX_NOT_PAYABLE', 'tx_id' => $id], 409);
            }
            if ($byId[$id]['bank_net_kurus'] === null) {
                $pdo->rollBack();
                json_response(['success'=>false, 'error'=>'SETTLEMENT_REQUIRED', 'tx_id'=>$id], 409);
            }
            $items[] = $byId[$id];
        }
        admin_assert_not_party($admin, [...array_column($items, 'master_id'), ...array_column($items, 'customer_id')]);
        if (eligible_bank_profiles($pdo, $items, null) === null) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'BANK_PAYOUT_NOT_ELIGIBLE'], 409);
        }
        $gross = array_sum(array_column($items, 'gross_kurus'));
        $net = array_sum(array_column($items, 'pro_net_kurus'));
        $fee = array_sum(array_column($items, 'platform_fee_kurus'));
        if ($net + $fee !== $gross) {
            throw new RuntimeException('KURUS_CONSERVATION_VIOLATION');
        }
        $code = 'PAY-' . gmdate('Ymd') . '-' . strtoupper(bin2hex(random_bytes(3)));
        $ins = $pdo->prepare(
            'INSERT INTO payout_batches (batch_code, idempotency_key, items_count, gross_kurus, pro_net_kurus, bank_net_kurus, platform_fee_kurus, items_json, created_by_admin_id)
             VALUES (:c, :k, :n, :g, :net, :bank, :fee, :items, :a)'
        );
        $ins->execute([':c' => $code, ':k' => $idem, ':n' => count($items), ':g' => $gross, ':net' => $net,
            ':bank'=>array_sum(array_column($items,'bank_net_kurus')), ':fee' => $fee, ':items' => json_encode($items, JSON_UNESCAPED_UNICODE), ':a' => $admin['id']]);
        $batchId = (int)$pdo->lastInsertId();
        $mark = $pdo->prepare('UPDATE escrow_transactions SET payout_batch_id = :b WHERE id = :id AND payout_batch_id IS NULL');
        foreach ($txIds as $id) {
            $mark->execute([':b' => $batchId, ':id' => $id]);
            if ($mark->rowCount() !== 1) {
                throw new RuntimeException('TX_ALREADY_BATCHED');
            }
        }
        admin_audit($admin, 'PAYOUT_BATCH_CREATED', 'PAYOUT_BATCH', (string)$batchId, null,
            ['batch_code' => $code, 'items' => count($items), 'gross_kurus' => $gross, 'pro_net_kurus' => $net, 'platform_fee_kurus' => $fee, 'idempotency_key' => $idem], '');
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    json_response(['success' => true, 'batch_id' => $batchId, 'batch_code' => $code], 201);
}

if ($action === 'payout_approve') {
    $admin = require_admin_permission('finance.payout_approve');
    require_admin_csrf($admin);
    $idem = require_idempotency_key();
    $reason = require_admin_reason($payload);
    $batchId = (int)($payload['batch_id'] ?? 0);
    $pdo->beginTransaction();
    try {
        admin_bind_money_key($pdo,$admin,$idem,'finance',$payload);
        $lock = $pdo->prepare('SELECT id, status, created_by_admin_id, items_count, items_json FROM payout_batches WHERE id = :id FOR UPDATE');
        $lock->execute([':id' => $batchId]);
        $b = $lock->fetch();
        if (!$b || $b['status'] !== 'PENDING_APPROVAL') {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'BATCH_NOT_PENDING'], 409);
        }
        if ((int)$b['created_by_admin_id'] === $admin['id']) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'FOUR_EYES_REQUIRED'], 403);
        }
        $items = json_decode((string)$b['items_json'], true) ?: [];
        finance_batch_parties($pdo, $admin, $batchId, (int)$b['items_count']);
        if (eligible_bank_profiles($pdo, $items, $batchId) === null) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'BANK_PAYOUT_NOT_ELIGIBLE'], 409);
        }
        $upd = $pdo->prepare("UPDATE payout_batches SET status = 'APPROVED', approved_by_admin_id = :a, approved_at = NOW() WHERE id = :id");
        $upd->execute([':a' => $admin['id'], ':id' => $batchId]);
        admin_audit($admin, 'PAYOUT_BATCH_APPROVED', 'PAYOUT_BATCH', (string)$batchId, ['status' => 'PENDING_APPROVAL'], ['status' => 'APPROVED', 'idempotency_key' => $idem], $reason);
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    json_response(['success' => true, 'status' => 'APPROVED']);
}

// The bank paid the exported file: APPROVED -> PAID with the bank's
// reference. failed_tx_ids (returned by the bank, e.g. closed IBAN) leave the
// batch and become payable again; if every item failed the batch is CANCELLED.
if ($action === 'payout_mark_paid') {
    $admin = require_admin_permission('finance.payout_approve');
    require_admin_csrf($admin);
    $idem = require_idempotency_key();
    $reason = require_admin_reason($payload);
    $batchId = (int)($payload['batch_id'] ?? 0);
    $bankRef = trim((string)($payload['bank_reference'] ?? ''));
    $failedIds = $payload['failed_tx_ids'] ?? [];
    if (!is_array($failedIds) || !array_is_list($failedIds)) {
        json_response(['success'=>false,'error'=>'INVALID_FAILED_TX'],422);
    }
    if (!payout_valid_bank_reference($bankRef)) {
        json_response(['success' => false, 'error' => 'BANK_REFERENCE_REQUIRED'], 422);
    }
    $pdo->beginTransaction();
    try {
        admin_bind_money_key($pdo,$admin,$idem,'finance',$payload);
        $lock = $pdo->prepare('SELECT id, batch_code, status, items_json, items_count, gross_kurus FROM payout_batches WHERE id = :id FOR UPDATE');
        $lock->execute([':id' => $batchId]);
        $b = $lock->fetch();
        if (!$b || $b['status'] !== 'APPROVED') {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'BATCH_NOT_APPROVED'], 409);
        }
        $items = json_decode((string)$b['items_json'], true) ?: [];
        finance_batch_parties($pdo, $admin, $batchId, (int)$b['items_count']);
        try {
            if (!$items || count($items) !== (int)$b['items_count']) {
                throw new DomainException('BATCH_ITEMS_MISMATCH');
            }
            if (array_filter($failedIds, static fn ($id) => !is_int($id) || $id <= 0)) {
                throw new DomainException('INVALID_FAILED_TX');
            }
            $kept = settlement_bank_result($items, $failedIds, $payload['bank_paid_kurus'] ?? null);
            if ($kept['items'] && !bank_matches_settlements($pdo, $kept['items'])) {
                throw new DomainException('SETTLEMENT_REQUIRED');
            }
        } catch (DomainException $e) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => $e->getMessage()], 422);
        }
        $status = $kept['items'] === [] ? 'CANCELLED' : 'PAID';
        $upd = $pdo->prepare(
            'UPDATE payout_batches SET status = :s, items_json = :items, items_count = :n, gross_kurus = :g, pro_net_kurus = :net,
                    platform_fee_kurus = :fee, bank_net_kurus = :bank, paid_at = NOW(), paid_by_admin_id = :a, bank_reference = :ref
             WHERE id = :id'
        );
        $upd->execute([
            ':s' => $status, ':items' => json_encode($kept['items'], JSON_UNESCAPED_UNICODE), ':n' => count($kept['items']),
            ':g' => $kept['gross'], ':net' => $kept['net'], ':bank'=>$kept['bank'], ':fee' => $kept['fee'], ':a' => $admin['id'], ':ref' => $bankRef, ':id' => $batchId,
        ]);
        $release = $pdo->prepare('UPDATE escrow_transactions SET payout_batch_id = NULL WHERE id = :id AND payout_batch_id = :b');
        foreach (array_unique(array_map('intval', $failedIds)) as $txId) {
            $release->execute([':id' => $txId, ':b' => $batchId]);
        }
        admin_audit($admin, 'PAYOUT_BATCH_' . $status, 'PAYOUT_BATCH', (string)$batchId,
            ['status' => 'APPROVED', 'items' => (int)$b['items_count'], 'gross_kurus' => (int)$b['gross_kurus']],
            ['status' => $status, 'items' => count($kept['items']), 'gross_kurus' => $kept['gross'],
             'bank_paid_kurus'=>$kept['bank'], 'bank_reference' => $bankRef,
             'failed_tx_ids' => array_values(array_unique(array_map('intval', $failedIds))), 'idempotency_key' => $idem], $reason);
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    // After commit: each paid pro hears about their own transfer (never fails the action).
    if ($status === 'PAID') {
        foreach (payout_net_by_pro($kept['items']) as $proId => $netKurus) {
            notify_marketplace($pdo, [$proId], 0, 'PAYOUT_SENT', ['priceKurus' => $netKurus]);
        }
    }
    json_response(['success' => true, 'status' => $status, 'items' => count($kept['items']), 'released_tx_ids' => array_values(array_unique(array_map('intval', $failedIds)))]);
}

json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
