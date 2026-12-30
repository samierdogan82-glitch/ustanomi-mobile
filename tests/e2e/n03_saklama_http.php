<?php
declare(strict_types=1);

/**
 * Isolated MySQL 8.0 + HTTP E2E for N03-SAKLAMA (SD-1..SD-7):
 *   - S-1 / SD-2: chained HMAC v1->v2 upgrade CLI (dry-run, apply, idempotent, collision abort) + live payout profile check
 *   - S-3 / SD-3: delete_account.php & admin process_deletion (Class A(a..d), active-escrow 409, other user preserved)
 *   - S-4 / SD-1 / SD-4 / SD-5: live scripts/retention-purge.php CLI (dry-run, apply across all 10 classes, idempotent, audit)
 */

if (getenv('USTANOMI_ENV') !== 'test' || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    exit(2);
}

require_once __DIR__ . '/job_clients.php';
require_once __DIR__ . '/../../includes/identity-hash.php';
require_once __DIR__ . '/../../includes/payout.php';
require_once __DIR__ . '/../../includes/media-quarantine.php';
require_once __DIR__ . '/../../includes/retention.php';

function sak(string $label, bool $ok, string $detail = ''): void
{
    check('SAKLAMA ' . $label, $ok, $detail);
    if (!$ok) {
        exit(1);
    }
}

$runCli = static function (string $relScript, array $args = []): array {
    $script = realpath(__DIR__ . '/../../' . $relScript);
    $cmd = array_merge([PHP_BINARY, $script], $args);
    $proc = proc_open($cmd, [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
    $out = (string)stream_get_contents($pipes[1]);
    $err = (string)stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    return [proc_close($proc), trim($out), trim($err)];
};

$idKey = identity_hash_key();
$uploadRoot = retention_uploads_root();
@mkdir($uploadRoot . '/documents', 0750, true);
@mkdir($uploadRoot . '/dm', 0750, true);
@mkdir($uploadRoot . '/videos', 0750, true);

// ============================================================================
// 1. S-1 / SD-2: In-place v1 -> v2 identity hash upgrade + live HTTP payout
// ============================================================================
$tcknPro = '62601815964';
$tcknOther = '18301661332';
$tcknMismatch = '10000000146';

$pdo->prepare("INSERT INTO user_kyc_identities (user_id, tckn_sha256, tckn_hash_v, tckn_masked, kvkk_consent_at, escrow_contract_consent_at, kyc_status, created_at)
    VALUES (?, ?, 1, '*********64', UTC_TIMESTAMP(), UTC_TIMESTAMP(), 'VERIFIED_ALGORITHMIC', UTC_TIMESTAMP()),
           (?, ?, 1, '*********32', UTC_TIMESTAMP(), UTC_TIMESTAMP(), 'VERIFIED_ALGORITHMIC', UTC_TIMESTAMP())")
    ->execute([$pro->id, identity_hash_v1($tcknPro), $other->id, identity_hash_v1($tcknOther)]);

$pdo->prepare("INSERT INTO pro_payout_profiles (user_id, legal_name, tax_id_hash, tax_id_hash_v, iban_encrypted, iban_masked, iban_last4, status, created_at, updated_at)
    VALUES (?, 'Test Usta', ?, 1, ?, 'TR33******************1326', '1326', 'READY', UTC_TIMESTAMP(), UTC_TIMESTAMP())")
    ->execute([$pro->id, identity_hash_v1($tcknPro), encrypt_iban('TR330006100519786457841326')]);

[$dCode, $dOut, $dErr] = $runCli('scripts/upgrade-identity-hash.php', ['--dry-run']);
$dJson = json_decode($dOut, true);
sak('S-1 dry-run reports v1 counts without mutating',
    $dCode === 0 && is_array($dJson) && !empty($dJson['ok'])
    && ($dJson['kyc_v1'] ?? -1) === 2 && ($dJson['payout_v1'] ?? -1) === 1
    && ($dJson['kyc_upgraded'] ?? -1) === 0
    && (int)$pdo->query("SELECT tckn_hash_v FROM user_kyc_identities WHERE user_id={$pro->id}")->fetchColumn() === 1,
    "code=$dCode out=$dOut err=$dErr");

[$aCode, $aOut, $aErr] = $runCli('scripts/upgrade-identity-hash.php', ['--apply']);
$aJson = json_decode($aOut, true);
sak('S-1 apply upgrades v1 -> v2 in-place without plaintext',
    $aCode === 0 && is_array($aJson) && !empty($aJson['ok'])
    && ($aJson['kyc_upgraded'] ?? -1) === 2 && ($aJson['payout_upgraded'] ?? -1) === 1
    && ($aJson['remaining_v1'] ?? -1) === 0
    && $pdo->query("SELECT tckn_sha256 FROM user_kyc_identities WHERE user_id={$pro->id}")->fetchColumn() === identity_hash($tcknPro, $idKey)
    && $pdo->query("SELECT tax_id_hash FROM pro_payout_profiles WHERE user_id={$pro->id}")->fetchColumn() === identity_hash($tcknPro, $idKey)
    && !str_contains($aOut, $tcknPro),
    "code=$aCode out=$aOut err=$aErr");

[$rCode, $rOut] = $runCli('scripts/upgrade-identity-hash.php', ['--apply']);
$rJson = json_decode($rOut, true);
sak('S-1 second apply is idempotent (remaining_v1=0)',
    $rCode === 0 && ($rJson['kyc_upgraded'] ?? -1) === 0 && ($rJson['payout_upgraded'] ?? -1) === 0 && ($rJson['remaining_v1'] ?? -1) === 0);

// Live HTTP TAX_ID_MISMATCH vs matching v2 payout save.
[$mmCode, $mmBody] = $pro->req('POST', '/api/pro_payout_profile.php', [
    'legalName' => 'Test Usta', 'taxId' => $tcknMismatch, 'iban' => 'TR330006100519786457841326',
]);
sak('S-1 HTTP payout rejects mismatched TCKN against v2 KYC', $mmCode === 400 && ($mmBody['errorCode'] ?? '') === 'TAX_ID_MISMATCH');
[$okCode, $okBody] = $pro->req('POST', '/api/pro_payout_profile.php', [
    'legalName' => 'Test Usta', 'taxId' => $tcknPro, 'iban' => 'TR330006100519786457841326',
]);
sak('S-1 HTTP payout accepts matching v2 TCKN', $okCode === 200 && ($okBody['status'] ?? '') === 'ok');

// Collision abort test (insert v1 row colliding with pro's v2 hash -> must exit non-zero with internal IDs only).
$pdo->prepare("INSERT INTO users (email,phone,phone_otp_verified,password_hash,full_name,role,is_active,created_at)
    VALUES ('col-s1@example.invalid','',0,'!','Col User','CUSTOMER',1,UTC_TIMESTAMP())")->execute();
$colUid = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO user_kyc_identities (user_id, tckn_sha256, tckn_hash_v, tckn_masked, kvkk_consent_at, escrow_contract_consent_at, kyc_status, created_at)
    VALUES (?, ?, 1, '*********64', UTC_TIMESTAMP(), UTC_TIMESTAMP(), 'PENDING_REVIEW', UTC_TIMESTAMP())")
    ->execute([$colUid, identity_hash_v1($tcknPro)]);
[$cCode, $cOut] = $runCli('scripts/upgrade-identity-hash.php', ['--apply']);
$cJson = json_decode($cOut, true);
sak('S-1 collision aborts with non-zero exit and internal IDs only',
    $cCode === 1 && is_array($cJson) && ($cJson['ok'] ?? true) === false
    && in_array($pro->id, $cJson['collision_user_ids'] ?? [], true)
    && in_array($colUid, $cJson['collision_user_ids'] ?? [], true)
    && !str_contains($cOut, $tcknPro));
$pdo->prepare('DELETE FROM user_kyc_identities WHERE user_id=?')->execute([$colUid]);

// ============================================================================
// 2. S-3 / SD-3: Class A account deletion (self + admin process_deletion)
// ============================================================================
$mkDoc = static function (int $uid, ?int $reqId, ?int $leadId, string $cat, string $ext = 'jpg') use ($pdo, $uploadRoot): string {
    $fn = bin2hex(random_bytes(16)) . '.' . $ext;
    file_put_contents($uploadRoot . '/documents/' . $fn, 'test-doc');
    $pdo->prepare('INSERT INTO uploaded_documents (uploader_user_id, service_request_id, lead_id, doc_category, stored_filename, detected_mime, file_size_bytes, sha256_checksum, created_at)
        VALUES (?,?,?,?,?,?,?,?,UTC_TIMESTAMP())')
        ->execute([$uid, $reqId, $leadId, $cat, $fn, $ext === 'pdf' ? 'application/pdf' : 'image/jpeg', 8, str_repeat('0', 64)]);
    return $fn;
};

// Unpaid lead owned by cust
$pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,created_at,updated_at)
    VALUES (?,'+905550000101','Unpaid','Tadilat & Dekorasyon','Konya','Gizli talep detayı','OPEN_FOR_OFFERS',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
    ->execute([$cust->id]);
$unpaidLeadId = (int)$pdo->lastInsertId();
$pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$unpaidLeadId, 'Unpaid adres']);
$unpaidPhoto = $mkDoc($cust->id, null, $unpaidLeadId, 'LEAD_PHOTO');

// Paid closed job owned by cust (assigned to pro)
$pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,created_at,updated_at)
    VALUES ('SAK-PAID-1',?,?,'Tadilat & Dekorasyon','Konya','Selçuklu','Ödenmiş iş','Sözleşme özeti',50000,'CUSTOMER_APPROVED_RELEASED',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
    ->execute([$cust->id, $pro->id]);
$paidJobId = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,assigned_pro_user_id,assigned_job_id,created_at,updated_at)
    VALUES (?,'+905550000101','Paid','Tadilat & Dekorasyon','Konya','Ödenmiş talep metni','COMPLETED',?,'SAK-PAID-1',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
    ->execute([$cust->id, $pro->id]);
$paidLeadId = (int)$pdo->lastInsertId();
$pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$paidLeadId, 'Paid ev adresi']);
$paidPhoto = $mkDoc($cust->id, null, $paidLeadId, 'LEAD_PHOTO');
$mebCust = $mkDoc($cust->id, null, null, 'MEB_MYK_CERTIFICATE', 'pdf');

// Closed WORKSHOP job for pro deletion test (owned by another customer)
$pdo->prepare("INSERT INTO users (email,phone,phone_otp_verified,password_hash,full_name,role,is_active,created_at)
    VALUES ('keep-cust@example.invalid','',0,'!','Keep Cust','CUSTOMER',1,UTC_TIMESTAMP())")->execute();
$keepCustId = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,service_location,created_at,updated_at)
    VALUES ('SAK-WS-1',?,?,'Oto Detailing & Kaplama','Konya','Karatay','Atölye işi','Detay',40000,'REFUNDED','WORKSHOP',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
    ->execute([$keepCustId, $pro->id]);
$pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,assigned_pro_user_id,assigned_job_id,service_location,created_at,updated_at)
    VALUES (?,'+905550000199','WS','Oto Detailing & Kaplama','Konya','Atölye metni','COMPLETED',?,'SAK-WS-1','WORKSHOP',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
    ->execute([$keepCustId, $pro->id]);
$wsLeadId = (int)$pdo->lastInsertId();
$pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$wsLeadId, 'Pro atölye adresi']);
$mebPro = $mkDoc($pro->id, null, null, 'MEB_MYK_CERTIFICATE', 'pdf');

// Active escrow blocks delete_account with 409.
$pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,created_at,updated_at)
    VALUES ('SAK-HOLD',?,?,'Elektrik','Konya','Meram','Açık','Açık',10000,'FUNDS_HELD_IN_POOL',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
    ->execute([$cust->id, $other->id]);
$holdId = (int)$pdo->lastInsertId();
[$blkCode, $blkBody] = $cust->req('POST', '/api/delete_account.php', ['confirm' => 'SIL']);
sak('S-3 active escrow blocks self deletion with 409', $blkCode === 409 && ($blkBody['errorCode'] ?? '') === 'ACTIVE_ESCROW_BLOCKS_DELETION');
$pdo->prepare('DELETE FROM service_requests WHERE id=?')->execute([$holdId]);

// Self delete customer
[$delCode] = $cust->req('POST', '/api/delete_account.php', ['confirm' => 'SIL']);
sak('S-3 self delete_account.php succeeds', $delCode === 200);
sak('S-3/SD-3 customer deletion removes A(a) all addresses, A(c) unpaid details/photo, A(d) MEB cert; keeps paid details/photo',
    (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id IN ($unpaidLeadId,$paidLeadId)")->fetchColumn() === 0
    && (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$wsLeadId")->fetchColumn() === 1
    && $pdo->query("SELECT details FROM leads WHERE id=$unpaidLeadId")->fetchColumn() === ''
    && $pdo->query("SELECT details FROM leads WHERE id=$paidLeadId")->fetchColumn() === 'Ödenmiş talep metni'
    && !is_file($uploadRoot . '/documents/' . $unpaidPhoto)
    && !is_file($uploadRoot . '/documents/' . $mebCust)
    && is_file($uploadRoot . '/documents/' . $paidPhoto)
    && (int)$pdo->query("SELECT COUNT(*) FROM service_requests WHERE id=$paidJobId")->fetchColumn() === 1);

// Admin process_deletion for pro (marks request first, then SUPER_ADMIN deletes)
$pdo->prepare("INSERT INTO admin_users (email,password_hash,full_name,role,is_active) VALUES ('super-sak@example.invalid','disabled','Super','SUPER_ADMIN',1)")->execute();
$aid = (int)$pdo->lastInsertId();
$tok = bin2hex(random_bytes(32));
$csrf = bin2hex(random_bytes(32));
$pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at)
    VALUES (?,?,?,1,'127.0.0.1','e2e',UTC_TIMESTAMP(),UTC_TIMESTAMP(),UTC_TIMESTAMP()+INTERVAL 12 HOUR)")
    ->execute([$aid, hash('sha256', $tok), $csrf]);
$pdo->prepare('UPDATE users SET deletion_requested_at = UTC_TIMESTAMP() WHERE id = ?')->execute([$pro->id]);
$ch = curl_init($base . '/api/admin/users.php');
curl_setopt_array($ch, [
    CURLOPT_POST           => true,
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_COOKIE         => 'ust_admin=' . $tok,
    CURLOPT_HTTPHEADER     => ['Content-Type: application/json', 'X-Admin-CSRF: ' . $csrf],
    CURLOPT_POSTFIELDS     => json_encode([
        'action'  => 'process_deletion',
        'user_id' => $pro->id,
        'reason'  => 'S-3 E2E KVKK hesap silme doğrulaması.',
    ], JSON_THROW_ON_ERROR),
]);
$admRaw = (string)curl_exec($ch);
$admCode = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
curl_close($ch);
sak('S-3/SD-3 admin process_deletion deletes pro WORKSHOP address copy & MEB cert',
    $admCode === 200
    && (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$wsLeadId")->fetchColumn() === 0
    && !is_file($uploadRoot . '/documents/' . $mebPro),
    "code=$admCode body=$admRaw");

// ============================================================================
// 3. S-4 / SD-1 / SD-4 / SD-5: Live retention-purge.php CLI on MySQL
// ============================================================================
$oldTs = gmdate('Y-m-d H:i:s', time() - (1105 * 86400));
$old35 = gmdate('Y-m-d H:i:s', time() - (35 * 86400));
$old2 = gmdate('Y-m-d H:i:s', time() - (2 * 86400));

// Aged cancelled lead with leftover address (30d)
$pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,created_at,updated_at)
    VALUES (?,'+905550000199','Cancelled','Elektrik','Konya','','CANCELLED',?,?)")
    ->execute([$keepCustId, $old35, $old35]);
$cancLeadId = (int)$pdo->lastInsertId();
$pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$cancLeadId, 'Silinecek iptal adresi']);

// Age paidJobId (customer deleted!) past 1095 days for Class B purge
$pdo->prepare('UPDATE service_requests SET updated_at = ? WHERE id = ?')->execute([$oldTs, $paidJobId]);
$pdo->prepare('UPDATE leads SET updated_at = ? WHERE id = ?')->execute([$oldTs, $paidLeadId]);

// Orphan DM upload older than 1 day
$orphanDm = bin2hex(random_bytes(16)) . '.jpg';
file_put_contents($uploadRoot . '/dm/' . $orphanDm, 'orphan');
$pdo->prepare('INSERT INTO dm_media_uploads (filename, uploader_user_id, message_id, created_at) VALUES (?,?,NULL,?)')
    ->execute([$orphanDm, $other->id, $old2]);

// Quarantine SD-5: moving a 60-day-old file stamps fresh mtime so it survives purge; aged quarantined file is deleted
$qFreshName = bin2hex(random_bytes(16)) . '.mp4';
file_put_contents($uploadRoot . '/videos/' . $qFreshName, 'fresh-quar');
touch($uploadRoot . '/videos/' . $qFreshName, time() - (60 * 86400));
quarantine_uploads(['videos/' . $qFreshName], $uploadRoot);

$qOldDir = $uploadRoot . '/' . USTANOMI_REMOVED_DIR . '/videos';
@mkdir($qOldDir, 0750, true);
$qOldName = bin2hex(random_bytes(16)) . '.mp4';
file_put_contents($qOldDir . '/' . $qOldName, 'old-quar');
touch($qOldDir . '/' . $qOldName, time() - (35 * 86400));

// Seed the remaining 6 transient retention classes (1 aged + 1 fresh each) so all 10 classes are exercised end-to-end.
$tsAgo = static fn(int $days): string => gmdate('Y-m-d H:i:s', time() - ($days * 86400));
$pdo->prepare("INSERT INTO security_audit_logs (action,target_type,target_id,ip_address,created_at) VALUES ('OLD_AUDIT','TEST','1','127.0.0.1',?),('NEW_AUDIT','TEST','2','127.0.0.1',?)")
    ->execute([$tsAgo(740), $tsAgo(1)]);
$audOldId = (int)$pdo->query("SELECT id FROM security_audit_logs WHERE action='OLD_AUDIT' LIMIT 1")->fetchColumn();
$audNewId = (int)$pdo->query("SELECT id FROM security_audit_logs WHERE action='NEW_AUDIT' LIMIT 1")->fetchColumn();

$pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at) VALUES (?,?,?,?,?,?,?,?,?),(?,?,?,?,?,?,?,?,?)")
    ->execute([
        $aid, hash('sha256', 'sak-adm-old'), hash('sha256', 'sak-ac1'), 1, '127.0.0.1', 'e2e', $tsAgo(40), $tsAgo(40), $tsAgo(35),
        $aid, hash('sha256', 'sak-adm-new'), hash('sha256', 'sak-ac2'), 1, '127.0.0.1', 'e2e', $tsAgo(1), $tsAgo(1), gmdate('Y-m-d H:i:s', time() + 86400),
    ]);
$admOldSessId = (int)$pdo->query("SELECT id FROM admin_sessions WHERE session_token_sha256='" . hash('sha256', 'sak-adm-old') . "'")->fetchColumn();
$admNewSessId = (int)$pdo->query("SELECT id FROM admin_sessions WHERE session_token_sha256='" . hash('sha256', 'sak-adm-new') . "'")->fetchColumn();

$pdo->prepare("INSERT INTO auth_sessions (user_id,token_hash,device_label,created_at,last_used_at,expires_at) VALUES (?,?,?,?,?,?),(?,?,?,?,?,?)")
    ->execute([
        $other->id, hash('sha256', 'sak-auth-old'), 'old', $tsAgo(70), $tsAgo(70), $tsAgo(65),
        $other->id, hash('sha256', 'sak-auth-new'), 'new', $tsAgo(1), $tsAgo(1), gmdate('Y-m-d H:i:s', time() + 86400),
    ]);
$authOldId = (int)$pdo->query("SELECT id FROM auth_sessions WHERE token_hash='" . hash('sha256', 'sak-auth-old') . "'")->fetchColumn();
$authNewId = (int)$pdo->query("SELECT id FROM auth_sessions WHERE token_hash='" . hash('sha256', 'sak-auth-new') . "'")->fetchColumn();

$pdo->prepare("INSERT INTO password_reset_tokens (user_id,token_sha256,expires_at,request_ip,created_at) VALUES (?,?,?,'127.0.0.1',?),(?,?,?,'127.0.0.1',?)")
    ->execute([
        $other->id, hash('sha256', 'sak-rst-old'), $tsAgo(35), $tsAgo(36),
        $other->id, hash('sha256', 'sak-rst-new'), gmdate('Y-m-d H:i:s', time() + 86400), $tsAgo(0),
    ]);
$rstOldId = (int)$pdo->query("SELECT id FROM password_reset_tokens WHERE token_sha256='" . hash('sha256', 'sak-rst-old') . "'")->fetchColumn();
$rstNewId = (int)$pdo->query("SELECT id FROM password_reset_tokens WHERE token_sha256='" . hash('sha256', 'sak-rst-new') . "'")->fetchColumn();

$pdo->prepare("INSERT INTO rate_limits (bucket,subject,window_start,hits) VALUES ('sak_e2e','old',?,1),('sak_e2e','new',?,1)")
    ->execute([$tsAgo(3), gmdate('Y-m-d H:i:s')]);

$pdo->prepare("INSERT INTO crash_reports (fingerprint,kind,message,app_version,platform,first_seen_at,last_seen_at) VALUES (?,'ERR','old','1.0','android',?,?),(?,'ERR','new','1.0','android',?,?)")
    ->execute([
        hash('sha256', 'sak-cr-old'), $tsAgo(100), $tsAgo(95),
        hash('sha256', 'sak-cr-new'), $tsAgo(1), $tsAgo(1),
    ]);
$crOldId = (int)$pdo->query("SELECT id FROM crash_reports WHERE fingerprint='" . hash('sha256', 'sak-cr-old') . "'")->fetchColumn();
$crNewId = (int)$pdo->query("SELECT id FROM crash_reports WHERE fingerprint='" . hash('sha256', 'sak-cr-new') . "'")->fetchColumn();

[$rdCode, $rdOut, $rdErr] = $runCli('scripts/retention-purge.php', ['--dry-run']);
$rdJson = json_decode($rdOut, true);
sak('S-4/SD-1 retention-purge.php --dry-run reports all 10 classes on MySQL and mutates nothing',
    $rdCode === 0 && is_array($rdJson)
    && ($rdJson['counts']['security_audit_logs'] ?? -1) === 1
    && ($rdJson['counts']['admin_sessions'] ?? -1) === 1
    && ($rdJson['counts']['auth_sessions'] ?? -1) === 1
    && ($rdJson['counts']['password_reset_tokens'] ?? -1) === 1
    && ($rdJson['counts']['rate_limits'] ?? -1) >= 1
    && ($rdJson['counts']['crash_reports'] ?? -1) === 1
    && ($rdJson['counts']['lead_addresses'] ?? -1) === 1
    && ($rdJson['counts']['deleted_job_records'] ?? -1) === 1
    && ($rdJson['counts']['dm_media_orphans'] ?? -1) === 1
    && ($rdJson['counts']['quarantine_media'] ?? -1) === 1
    && is_file($uploadRoot . '/documents/' . $paidPhoto)
    && is_file($qOldDir . '/' . $qOldName),
    "code=$rdCode out=$rdOut err=$rdErr");

[$raCode, $raOut, $raErr] = $runCli('scripts/retention-purge.php', ['--apply']);
clearstatcache();
$raJson = json_decode($raOut, true);
$raChecks = [
    'code'   => $raCode === 0,
    'counts' => ($raJson['counts']['security_audit_logs'] ?? -1) === 1
        && ($raJson['counts']['admin_sessions'] ?? -1) === 1
        && ($raJson['counts']['auth_sessions'] ?? -1) === 1
        && ($raJson['counts']['password_reset_tokens'] ?? -1) === 1
        && ($raJson['counts']['rate_limits'] ?? -1) >= 1
        && ($raJson['counts']['crash_reports'] ?? -1) === 1
        && ($raJson['counts']['lead_addresses'] ?? -1) === 1
        && ($raJson['counts']['deleted_job_records'] ?? -1) === 1
        && ($raJson['counts']['dm_media_orphans'] ?? -1) === 1
        && ($raJson['counts']['quarantine_media'] ?? -1) === 1,
    'aud_old_del'    => (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE id=$audOldId")->fetchColumn() === 0,
    'aud_new_kept'   => (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE id=$audNewId")->fetchColumn() === 1,
    'adm_old_del'    => (int)$pdo->query("SELECT COUNT(*) FROM admin_sessions WHERE id=$admOldSessId")->fetchColumn() === 0,
    'adm_new_kept'   => (int)$pdo->query("SELECT COUNT(*) FROM admin_sessions WHERE id=$admNewSessId")->fetchColumn() === 1,
    'auth_old_del'   => (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE id=$authOldId")->fetchColumn() === 0,
    'auth_new_kept'  => (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE id=$authNewId")->fetchColumn() === 1,
    'rst_old_del'    => (int)$pdo->query("SELECT COUNT(*) FROM password_reset_tokens WHERE id=$rstOldId")->fetchColumn() === 0,
    'rst_new_kept'   => (int)$pdo->query("SELECT COUNT(*) FROM password_reset_tokens WHERE id=$rstNewId")->fetchColumn() === 1,
    'rl_old_del'     => (int)$pdo->query("SELECT COUNT(*) FROM rate_limits WHERE bucket='sak_e2e' AND subject='old'")->fetchColumn() === 0,
    'rl_new_kept'    => (int)$pdo->query("SELECT COUNT(*) FROM rate_limits WHERE bucket='sak_e2e' AND subject='new'")->fetchColumn() === 1,
    'cr_old_del'     => (int)$pdo->query("SELECT COUNT(*) FROM crash_reports WHERE id=$crOldId")->fetchColumn() === 0,
    'cr_new_kept'    => (int)$pdo->query("SELECT COUNT(*) FROM crash_reports WHERE id=$crNewId")->fetchColumn() === 1,
    'canc_addr_gone' => (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$cancLeadId")->fetchColumn() === 0,
    'job_row_kept'   => (int)$pdo->query("SELECT COUNT(*) FROM service_requests WHERE id=$paidJobId")->fetchColumn() === 1,
    'job_title_blk'  => $pdo->query("SELECT title FROM service_requests WHERE id=$paidJobId")->fetchColumn() === '',
    'lead_det_blk'   => $pdo->query("SELECT details FROM leads WHERE id=$paidLeadId")->fetchColumn() === '',
    'paid_photo_del' => !is_file($uploadRoot . '/documents/' . $paidPhoto),
    'dm_orphan_del'  => !is_file($uploadRoot . '/dm/' . $orphanDm),
    'q_old_del'      => !is_file($qOldDir . '/' . $qOldName),
    'q_fresh_kept'   => is_file($uploadRoot . '/' . USTANOMI_REMOVED_DIR . '/videos/' . $qFreshName),
    'audit_row'      => (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE action='RETENTION_PURGE'")->fetchColumn() === 1,
];
sak('S-4/SD-4/SD-5 retention-purge.php --apply cleans all 10 expired classes & keeps fresh entries + job row',
    !in_array(false, $raChecks, true),
    'checks=' . json_encode($raChecks) . " out=$raOut err=$raErr");

[$rrCode, $rrOut] = $runCli('scripts/retention-purge.php', ['--apply']);
$rrJson = json_decode($rrOut, true);
sak('S-4 second retention-purge.php --apply is idempotent (total=0)',
    $rrCode === 0 && ($rrJson['total'] ?? -1) === 0);
