<?php
declare(strict_types=1);

/**
 * DB verification for N03-SAKLAMA (S-1 / S-3 / S-4) under tests/php_db/run-all.sh.
 * Skips cleanly when DB_NAME is not configured.
 */

if (!getenv('DB_NAME')) {
    echo "SKIPPED: DB_NAME not set\n";
    exit(0);
}

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/identity-hash.php';
require_once __DIR__ . '/../../includes/account-deletion.php';
require_once __DIR__ . '/../../includes/retention.php';

$pdo = db();
$failures = 0;
$check = static function (string $name, bool $ok) use (&$failures): void {
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
};

$key = random_bytes(32);
$pdo->beginTransaction();
try {
    // S-1: v1 -> v2 upgrade
    $pdo->exec("INSERT INTO users (email,phone,phone_otp_verified,password_hash,full_name,role,is_active,created_at)
        VALUES ('db-s1-" . bin2hex(random_bytes(3)) . "@example.invalid','',0,'!','DB S1','MASTER',1,UTC_TIMESTAMP())");
    $uid = (int)$pdo->lastInsertId();
    $v1 = identity_hash_v1('62601815964');
    $pdo->prepare("INSERT INTO user_kyc_identities (user_id,tckn_sha256,tckn_hash_v,tckn_masked,kvkk_consent_at,escrow_contract_consent_at,kyc_status,created_at)
        VALUES (?,?,1,'*********64',UTC_TIMESTAMP(),UTC_TIMESTAMP(),'PENDING_REVIEW',UTC_TIMESTAMP())")
        ->execute([$uid, $v1]);
    $res1 = identity_upgrade_v1_rows($pdo, $key, true);
    $check('S-1 DB upgrade succeeds and sets v2 HMAC',
        $res1['ok'] && $res1['kyc_upgraded'] >= 1
        && $pdo->query("SELECT tckn_sha256 FROM user_kyc_identities WHERE user_id=$uid")->fetchColumn() === identity_hash_upgrade($v1, $key));

    // S-3: account_deletion_statements cleans both customer and pro WORKSHOP lead_addresses
    $stmts = account_deletion_statements($uid, deleted_user_email($uid, 'abcdef12'), deleted_user_phone($uid));
    $laCount = count(array_filter(account_deletion_tables($stmts), static fn(string $t): bool => $t === 'lead_addresses'));
    $check('S-3 includes both A(a) and A(b) lead_addresses deletes', $laCount === 2);

    // S-4: retention dry-run executes cleanly on MySQL
    $ret = retention_purge($pdo, sys_get_temp_dir(), false);
    $check('S-4 retention_purge dry-run runs cleanly on MySQL', isset($ret['counts']['deleted_job_records'], $ret['counts']['lead_addresses']));
} finally {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
}

exit($failures === 0 ? 0 : 1);
