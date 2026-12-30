<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/account-deletion.php';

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
    // Blocked while money is in the pool or earnings are unpaid; otherwise the
    // content cleanup + PII anonymisation (financial ledger rows are kept).
    $done = account_delete_now($pdo, $uid);
    $pdo->commit();
    account_deletion_finish($done);

    log_security_audit('KVKK_ACCOUNT_DELETED_ANONYMIZED', 'USER', (string)$uid, ['tables' => $done['tables']]);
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
    if ($e instanceof AccountDeletionBlocked) {
        json_response(['status' => 'error', 'errorCode' => $e->errorCode, 'message' => $e->getMessage()], 409);
    }
    error_log('delete_account failed: ' . get_debug_type($e));
    json_response(['status' => 'error', 'errorCode' => 'SERVER_ERROR', 'message' => 'Hesap şu an silinemedi. Lütfen daha sonra tekrar deneyin.'], 500);
}
