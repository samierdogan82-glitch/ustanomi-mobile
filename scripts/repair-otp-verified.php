<?php
declare(strict_types=1);

/**
 * CLI-only repair for real OTP accounts missing phone_otp_verified=1 despite
 * having a corroborating OTP_LOGIN or OTP_USER_CREATED security_audit_logs row
 * and a @phone.ustanomi.invalid placeholder e-mail.
 *
 * Dry-run by default (prints only internal user IDs, never raw phone/email):
 *   php scripts/repair-otp-verified.php
 *   php scripts/repair-otp-verified.php --apply --reason="Incident #..."
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/auth-sessions.php';
require_once __DIR__ . '/../includes/otp-login.php';

$apply = in_array('--apply', $argv, true);
$reason = '';
foreach ($argv as $arg) {
    if (str_starts_with($arg, '--reason=')) {
        $reason = trim(substr($arg, 9));
    }
}
if ($apply && mb_strlen($reason) < 5) {
    fwrite(STDERR, "error: --apply requires --reason=\"...\" (min 5 chars)\n");
    exit(2);
}

$pdo = db();
$domainPattern = '%@' . USTANOMI_PHONE_EMAIL_DOMAIN;
$stmt = $pdo->prepare(
    "SELECT u.id
     FROM users u
     WHERE u.is_active = 1
       AND u.is_suspended = 0
       AND u.phone_otp_verified = 0
       AND u.phone LIKE '+905%'
       AND u.email = CONCAT(SUBSTRING(u.phone, 2), '@', :domain)
       AND EXISTS (
           SELECT 1 FROM security_audit_logs a
           WHERE a.target_type = 'USER'
             AND a.target_id = CAST(u.id AS CHAR CHARACTER SET utf8mb4) COLLATE utf8mb4_unicode_ci
             AND a.action IN ('OTP_USER_CREATED', 'OTP_LOGIN')
       )
     ORDER BY u.id ASC"
);
$stmt->execute([':domain' => USTANOMI_PHONE_EMAIL_DOMAIN]);
$ids = array_map('intval', $stmt->fetchAll(PDO::FETCH_COLUMN));

if ($ids === []) {
    echo "candidates=0\n";
    exit(0);
}

echo 'candidates=' . count($ids) . ' ids=' . implode(',', $ids) . "\n";
if (!$apply) {
    echo "dry-run only (pass --apply --reason=\"...\" to update)\n";
    exit(0);
}

$repaired = [];
foreach ($ids as $id) {
    $pdo->beginTransaction();
    try {
        $lock = $pdo->prepare(
            "SELECT id FROM users
             WHERE id = :id AND is_active = 1 AND is_suspended = 0 AND phone_otp_verified = 0 AND email LIKE :dom
             FOR UPDATE"
        );
        $lock->execute([':id' => $id, ':dom' => $domainPattern]);
        if (!$lock->fetchColumn()) {
            $pdo->rollBack();
            continue;
        }
        $pdo->prepare('UPDATE users SET phone_otp_verified = 1 WHERE id = :id')->execute([':id' => $id]);
        auth_sessions_revoke_user($pdo, $id, 'OTP_VERIFIED_REPAIRED');
        $pdo->commit();
        log_security_audit('OTP_VERIFIED_REPAIRED', 'USER', (string)$id, ['reason' => mb_substr($reason, 0, 200)]);
        $repaired[] = $id;
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
}

echo 'repaired=' . count($repaired) . ' ids=' . implode(',', $repaired) . "\n";
