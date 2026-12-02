<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/account-deletion.php';
require_once __DIR__ . '/../includes/auth-sessions.php';

/**
 * KVKK Article 7, Apple App Store Guideline 5.1.1(v) & Google Play Data Safety
 * Account Deletion & PII Anonymization Endpoint
 * Blocks deletion if the user has active unresolved Escrow Pool transactions.
 * The ordered cleanup lives in includes/account-deletion.php (tested).
 */
init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('delete_account', 3, 600);

$user = require_authenticated_user(['CUSTOMER', 'MASTER']);
$uid  = (int)$user['id'];

$pdo = db();
$pdo->beginTransaction();

try {
    // 1. Ensure no active funds are locked in the Escrow Pool (FUNDS_HELD_IN_POOL / WORK_IN_PROGRESS / DISPUTED)
    $activeEscrowStmt = $pdo->prepare(
        'SELECT COUNT(*) AS active_cnt
         FROM service_requests
         WHERE (customer_id = :uid1 OR master_id = :uid2)
           AND escrow_status IN ("PENDING_PAYMENT", "FUNDS_HELD_IN_POOL", "WORK_IN_PROGRESS", "DISPUTED")'
    );
    $activeEscrowStmt->execute([':uid1' => $uid, ':uid2' => $uid]);
    $activeRow = $activeEscrowStmt->fetch();

    if ((int)($activeRow['active_cnt'] ?? 0) > 0) {
        throw new RuntimeException('Güvenli Havuzda devam eden veya bloke edilmiş bir işleminiz bulunuyor. Lütfen önce aktif iş/teslim sürecini tamamlayınız.');
    }

    // A pro whose released earnings are not paid out yet keeps the account
    // (and the IBAN) until the payout is done.
    $unpaid = $pdo->prepare("SELECT COUNT(*) FROM escrow_transactions t JOIN service_requests r ON r.id = t.service_request_id
        LEFT JOIN payout_batches b ON b.id = t.payout_batch_id
        WHERE r.master_id = :uid AND t.status = 'RELEASED_TO_MASTER' AND (t.payout_batch_id IS NULL OR b.status <> 'PAID')");
    $unpaid->execute([':uid' => $uid]);
    if ((int)$unpaid->fetchColumn() > 0) {
        throw new RuntimeException('Ödemesi henüz yapılmamış kazancınız var. Ödeme tamamlandıktan sonra hesabınızı silebilirsiniz.');
    }

    // Files to remove after commit (KYC scans, chat photos, public media).
    $files = account_deletion_files($pdo, $uid);

    // The photo file goes too, once the row no longer points at it (after commit).
    $avatarStmt = $pdo->prepare('SELECT avatar_path FROM users WHERE id = :id');
    $avatarStmt->execute([':id' => $uid]);
    $avatarFile = $avatarStmt->fetchColumn();

    // 2. Content cleanup + PII anonymisation (financial ledger rows are kept).
    $statements = account_deletion_statements(
        $uid,
        deleted_user_email($uid, bin2hex(random_bytes(4))),
        deleted_user_phone($uid)
    );
    run_account_deletion($pdo, $statements);
    auth_sessions_revoke_user($pdo, $uid, 'DELETED');

    $pdo->commit();
    account_delete_upload_files($files['delete']);
    quarantine_uploads($files['quarantine']);
    if (is_string($avatarFile) && preg_match('/^[a-f0-9]{32}\.jpg$/', $avatarFile) === 1) {
        @unlink(dirname(__DIR__) . '/uploads/avatars/' . $avatarFile);
    }

    log_security_audit('KVKK_ACCOUNT_DELETED_ANONYMIZED', 'USER', (string)$uid,
        ['tables' => array_values(array_unique(account_deletion_tables($statements)))]);
    session_unset();
    session_destroy();

    json_response([
        'status'  => 'ok',
        'message' => 'Hesabınız ve kimlik verileriniz KVKK Madde 7 kapsamında kalıcı olarak anonimleştirildi ve silindi.',
    ]);
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    // Only our own refusals are shown; anything else is a server error
    // whose text (possibly SQL) never reaches the user.
    if ($e instanceof RuntimeException && !($e instanceof PDOException)) {
        json_response(['status' => 'error', 'errorCode' => 'ACTIVE_ESCROW_BLOCKS_DELETION', 'message' => $e->getMessage()], 409);
    }
    error_log('delete_account failed: ' . $e->getMessage());
    json_response(['status' => 'error', 'errorCode' => 'SERVER_ERROR', 'message' => 'Hesap şu an silinemedi. Lütfen daha sonra tekrar deneyin.'], 500);
}
