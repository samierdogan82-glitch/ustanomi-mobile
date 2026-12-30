<?php
declare(strict_types=1);

/**
 * Real MySQL DB verification for N03-SAKLAMA (S-1 / S-3 / S-4, ND-4) under tests/php_db/run-all.sh.
 * Skips cleanly when DB_NAME is not configured.
 *
 * Manages its own commits (since retention_purge() opens per-batch transactions)
 * and cleans up every synthetic row and temp file in finally.
 */

if (!getenv('DB_NAME')) {
    echo "SKIPPED: DB_NAME not set\n";
    exit(0);
}

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/identity-hash.php';
require_once __DIR__ . '/../../includes/account-deletion.php';
require_once __DIR__ . '/../../includes/media-quarantine.php';
require_once __DIR__ . '/../../includes/retention.php';

$pdo = db();
$failures = 0;
$check = static function (string $name, bool $ok, string $detail = '') use (&$failures): void {
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($ok || $detail === '' ? '' : " ($detail)") . "\n";
    if (!$ok) {
        $failures++;
    }
};

$rmTree = static function (string $dir) use (&$rmTree): void {
    if (!is_dir($dir)) {
        return;
    }
    foreach (scandir($dir) ?: [] as $item) {
        if ($item === '.' || $item === '..') {
            continue;
        }
        $p = $dir . '/' . $item;
        if (is_dir($p) && !is_link($p)) {
            $rmTree($p);
        } else {
            @unlink($p);
        }
    }
    @rmdir($dir);
};

$tag = bin2hex(random_bytes(4));
$tmpUploads = sys_get_temp_dir() . '/ust-saklama-db-' . $tag;
$oldIdHashKey = getenv('USTANOMI_ID_HASH_KEY');
$userIds = [];
$leadIds = [];
$reqIds = [];
$docFiles = [];
$adminIds = [];
$auditIds = [];
$crashIds = [];
$dmIds = [];
$rlBuckets = [];
$reqCodes = [];

try {
    mkdir($tmpUploads . '/documents', 0700, true);
    mkdir($tmpUploads . '/dm', 0700, true);
    mkdir($tmpUploads . '/videos', 0700, true);
    mkdir($tmpUploads . '/' . USTANOMI_REMOVED_DIR . '/videos', 0700, true);

    $key = random_bytes(32);
    putenv('USTANOMI_ID_HASH_KEY=' . base64_encode($key));

    $mkUser = static function (string $prefix, string $role) use ($pdo, $tag, &$userIds): int {
        $pdo->prepare("INSERT INTO users (email,phone,phone_otp_verified,password_hash,full_name,role,is_active,created_at)
            VALUES (?,'',0,'!',?,?,1,UTC_TIMESTAMP())")
            ->execute(["sak-$prefix-$tag@example.invalid", "DB $prefix", $role]);
        $id = (int)$pdo->lastInsertId();
        $userIds[] = $id;
        return $id;
    };

    $mkDoc = static function (int $uid, ?int $reqId, ?int $leadId, string $cat, string $ext = 'jpg') use ($pdo, $tmpUploads, &$docFiles): string {
        $fn = bin2hex(random_bytes(16)) . '.' . $ext;
        $path = $tmpUploads . '/documents/' . $fn;
        file_put_contents($path, 'db-test-doc');
        $docFiles[] = $path;
        $pdo->prepare('INSERT INTO uploaded_documents (uploader_user_id, service_request_id, lead_id, doc_category, stored_filename, detected_mime, file_size_bytes, sha256_checksum, created_at)
            VALUES (?,?,?,?,?,?,?,?,UTC_TIMESTAMP())')
            ->execute([$uid, $reqId, $leadId, $cat, $fn, $ext === 'pdf' ? 'application/pdf' : 'image/jpeg', 11, str_repeat('0', 64)]);
        return $fn;
    };

    $s1Uid = $mkUser('s1', 'MASTER');
    $delCustId = $mkUser('delcust', 'CUSTOMER');
    $delProId = $mkUser('delpro', 'MASTER');
    $keepCustId = $mkUser('keepcust', 'CUSTOMER');
    $keepProId = $mkUser('keeppro', 'MASTER');
    $otherId = $mkUser('other', 'CUSTOMER');

    // --- S-1: v1 -> v2 upgrade in-place, idempotent ---
    $v1 = identity_hash_v1('62601815964');
    $pdo->prepare("INSERT INTO user_kyc_identities (user_id,tckn_sha256,tckn_hash_v,tckn_masked,kvkk_consent_at,escrow_contract_consent_at,kyc_status,created_at)
        VALUES (?,?,1,'*********64',UTC_TIMESTAMP(),UTC_TIMESTAMP(),'PENDING_REVIEW',UTC_TIMESTAMP())")
        ->execute([$s1Uid, $v1]);
    $res1 = identity_upgrade_v1_rows($pdo, $key, true);
    $res2 = identity_upgrade_v1_rows($pdo, $key, true);
    $check('S-1 DB upgrade sets v2 HMAC and second run is idempotent',
        $res1['ok'] && $res1['kyc_upgraded'] >= 1
        && $pdo->query("SELECT tckn_sha256 FROM user_kyc_identities WHERE user_id=$s1Uid")->fetchColumn() === identity_hash_upgrade($v1, $key)
        && $res2['ok'] && $res2['kyc_upgraded'] === 0);

    // --- S-3: real MySQL account_delete_now() + account_deletion_finish() ---
    // 1. Unpaid lead by delCustId (must be scrubbed, address/offer/photo removed)
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,created_at,updated_at)
        VALUES (?,'+905550009001','Unpaid','Tadilat & Dekorasyon','Konya','Unpaid gizli','OPEN_FOR_OFFERS',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$delCustId]);
    $unpaidLeadId = (int)$pdo->lastInsertId();
    $leadIds[] = $unpaidLeadId;
    $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$unpaidLeadId, 'Unpaid adres']);
    $pdo->prepare("INSERT INTO pro_offers (lead_id,pro_user_id,sub_merchant_id,pro_display_name,category,price_kurus,estimated_duration,warranty_label,proposal_note,state,created_at,updated_at)
        VALUES (?,?,'','Keep Pro','Tadilat & Dekorasyon',10000,'1 gün','Yok','Not','PENDING',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$unpaidLeadId, $keepProId]);
    $unpaidPhoto = $mkDoc($delCustId, null, $unpaidLeadId, 'LEAD_PHOTO');

    // 2. Paid completed job by delCustId (aged later for Class B purge)
    $codeOld = 'SDB-OLD-' . $tag;
    $reqCodes[] = $codeOld;
    $pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,created_at,updated_at)
        VALUES (?,?,?,'Tadilat & Dekorasyon','Konya','Selçuklu','Eski Ödenmiş','Eski açıklama',50000,'CUSTOMER_APPROVED_RELEASED',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$codeOld, $delCustId, $keepProId]);
    $paidOldJobId = (int)$pdo->lastInsertId();
    $reqIds[] = $paidOldJobId;
    $pdo->prepare("INSERT INTO escrow_transactions (service_request_id,provider,provider_reference,amount_cents,status,created_at,updated_at)
        VALUES (?,'FAKE',?,50000,'RELEASED_TO_MASTER',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$paidOldJobId, 'ref-old-' . $tag]);
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,assigned_pro_user_id,assigned_job_id,created_at,updated_at)
        VALUES (?,'+905550009001','Paid Old','Tadilat & Dekorasyon','Konya','Eski talep metni','COMPLETED',?,?,UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$delCustId, $keepProId, $codeOld]);
    $paidOldLeadId = (int)$pdo->lastInsertId();
    $leadIds[] = $paidOldLeadId;
    $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$paidOldLeadId, 'Paid ev adresi']);
    $paidOldPhoto = $mkDoc($delCustId, null, $paidOldLeadId, 'LEAD_PHOTO');

    // 3. Fresh completed job by delCustId (must survive 1095-day Class B purge)
    $codeFresh = 'SDB-NEW-' . $tag;
    $reqCodes[] = $codeFresh;
    $pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,created_at,updated_at)
        VALUES (?,?,?,'Tadilat & Dekorasyon','Konya','Meram','Taze Ödenmiş','Taze açıklama',60000,'CUSTOMER_APPROVED_RELEASED',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$codeFresh, $delCustId, $keepProId]);
    $paidFreshJobId = (int)$pdo->lastInsertId();
    $reqIds[] = $paidFreshJobId;
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,assigned_pro_user_id,assigned_job_id,created_at,updated_at)
        VALUES (?,'+905550009001','Paid Fresh','Tadilat & Dekorasyon','Konya','Taze talep metni','COMPLETED',?,?,UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$delCustId, $keepProId, $codeFresh]);
    $paidFreshLeadId = (int)$pdo->lastInsertId();
    $leadIds[] = $paidFreshLeadId;
    $paidFreshPhoto = $mkDoc($delCustId, null, $paidFreshLeadId, 'LEAD_PHOTO');

    // 4. Workshop job for delProId + MEB_MYK_CERTIFICATE
    $codeWs = 'SDB-WS-' . $tag;
    $reqCodes[] = $codeWs;
    $pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,service_location,created_at,updated_at)
        VALUES (?,?,?,'Oto Detailing & Kaplama','Konya','Karatay','Atölye','Detay',40000,'REFUNDED','WORKSHOP',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$codeWs, $keepCustId, $delProId]);
    $reqIds[] = (int)$pdo->lastInsertId();
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,assigned_pro_user_id,assigned_job_id,service_location,created_at,updated_at)
        VALUES (?,'+905550009002','WS','Oto Detailing & Kaplama','Konya','Atölye metni','COMPLETED',?,?,'WORKSHOP',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$keepCustId, $delProId, $codeWs]);
    $wsLeadId = (int)$pdo->lastInsertId();
    $leadIds[] = $wsLeadId;
    $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$wsLeadId, 'Pro atölye adresi']);
    $mebPro = $mkDoc($delProId, null, null, 'MEB_MYK_CERTIFICATE', 'pdf');

    // 5. Unrelated user's lead, address, doc & file (must remain completely untouched)
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,created_at,updated_at)
        VALUES (?,'+905550009003','Diğer','Klima & İklimlendirme','Konya','Dokunulmasın','OPEN_FOR_OFFERS',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
        ->execute([$otherId]);
    $otherLeadId = (int)$pdo->lastInsertId();
    $leadIds[] = $otherLeadId;
    $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$otherLeadId, 'Diğer adres']);
    $otherPhoto = $mkDoc($otherId, null, $otherLeadId, 'LEAD_PHOTO');

    // Apply real account deletion for delCustId and delProId
    $pdo->beginTransaction();
    $doneCust = account_delete_now($pdo, $delCustId);
    $pdo->commit();
    account_deletion_finish($doneCust, $tmpUploads);

    $pdo->beginTransaction();
    $donePro = account_delete_now($pdo, $delProId);
    $pdo->commit();
    account_deletion_finish($donePro, $tmpUploads);

    $check('S-3 unpaid lead purged (address, details, phone anonymised, photo file); pro offer row kept',
        (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$unpaidLeadId")->fetchColumn() === 0
        && $pdo->query("SELECT details FROM leads WHERE id=$unpaidLeadId")->fetchColumn() === ''
        && str_starts_with((string)$pdo->query("SELECT phone FROM leads WHERE id=$unpaidLeadId")->fetchColumn(), 'del_')
        && (int)$pdo->query("SELECT COUNT(*) FROM uploaded_documents WHERE lead_id=$unpaidLeadId")->fetchColumn() === 0
        && !is_file($tmpUploads . '/documents/' . $unpaidPhoto)
        && (int)$pdo->query("SELECT COUNT(*) FROM pro_offers WHERE lead_id=$unpaidLeadId")->fetchColumn() === 1);
    $check('S-3 completed job row preserved while A(a) lead_addresses deleted and Class B photo kept',
        (int)$pdo->query("SELECT COUNT(*) FROM service_requests WHERE id=$paidOldJobId")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM escrow_transactions WHERE service_request_id=$paidOldJobId")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$paidOldLeadId")->fetchColumn() === 0
        && is_file($tmpUploads . '/documents/' . $paidOldPhoto));
    $check('S-3 workshop A(b) address copy and pro MEB_MYK_CERTIFICATE deleted',
        (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$wsLeadId")->fetchColumn() === 0
        && !is_file($tmpUploads . '/documents/' . $mebPro));
    $check('S-3 unrelated user lead, address, and photo untouched',
        $pdo->query("SELECT details FROM leads WHERE id=$otherLeadId")->fetchColumn() === 'Dokunulmasın'
        && (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$otherLeadId")->fetchColumn() === 1
        && is_file($tmpUploads . '/documents/' . $otherPhoto));

    // --- S-4: real MySQL retention_purge() across ALL 10 rules (1 aged + 1 fresh each) ---
    $ts = static fn(int $daysAgo): string => gmdate('Y-m-d H:i:s', time() - ($daysAgo * 86400));

    // 1. security_audit_logs (730d)
    $pdo->prepare("INSERT INTO security_audit_logs (action,target_type,target_id,ip_address,created_at) VALUES (?,?,?,?,?)")
        ->execute(["DB_TEST_OLD_$tag", 'TEST', $tag, '127.0.0.1', $ts(740)]);
    $audOld = (int)$pdo->lastInsertId();
    $auditIds[] = $audOld;
    $pdo->prepare("INSERT INTO security_audit_logs (action,target_type,target_id,ip_address,created_at) VALUES (?,?,?,?,?)")
        ->execute(["DB_TEST_NEW_$tag", 'TEST', $tag, '127.0.0.1', $ts(1)]);
    $audNew = (int)$pdo->lastInsertId();
    $auditIds[] = $audNew;

    // 2. admin_sessions (30d)
    $pdo->prepare("INSERT INTO admin_users (email,password_hash,full_name,role,is_active) VALUES (?,'disabled','DB Admin','SUPER_ADMIN',1)")
        ->execute(["adm-sak-$tag@example.invalid"]);
    $admId = (int)$pdo->lastInsertId();
    $adminIds[] = $admId;
    $pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at) VALUES (?,?,?,1,'127.0.0.1','t',?,?,?)")
        ->execute([$admId, hash('sha256', "ao-$tag"), hash('sha256', "ac-$tag"), $ts(40), $ts(40), $ts(35)]);
    $admSessOld = (int)$pdo->lastInsertId();
    $pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at) VALUES (?,?,?,1,'127.0.0.1','t',?,?,?)")
        ->execute([$admId, hash('sha256', "an-$tag"), hash('sha256', "ad-$tag"), $ts(1), $ts(1), gmdate('Y-m-d H:i:s', time() + 86400)]);
    $admSessNew = (int)$pdo->lastInsertId();

    // 3. auth_sessions (60d)
    $pdo->prepare('INSERT INTO auth_sessions (user_id,token_hash,device_label,created_at,last_used_at,expires_at) VALUES (?,?,?,?,?,?)')
        ->execute([$otherId, hash('sha256', "so-$tag"), 'old', $ts(70), $ts(70), $ts(65)]);
    $authOld = (int)$pdo->lastInsertId();
    $pdo->prepare('INSERT INTO auth_sessions (user_id,token_hash,device_label,created_at,last_used_at,expires_at) VALUES (?,?,?,?,?,?)')
        ->execute([$otherId, hash('sha256', "sn-$tag"), 'new', $ts(1), $ts(1), gmdate('Y-m-d H:i:s', time() + 86400)]);
    $authNew = (int)$pdo->lastInsertId();

    // 4. password_reset_tokens (30d)
    $pdo->prepare("INSERT INTO password_reset_tokens (user_id,token_sha256,expires_at,request_ip,created_at) VALUES (?,?,?,'127.0.0.1',?)")
        ->execute([$otherId, hash('sha256', "ro-$tag"), $ts(35), $ts(36)]);
    $rstOld = (int)$pdo->lastInsertId();
    $pdo->prepare("INSERT INTO password_reset_tokens (user_id,token_sha256,expires_at,request_ip,created_at) VALUES (?,?,?,'127.0.0.1',?)")
        ->execute([$otherId, hash('sha256', "rn-$tag"), gmdate('Y-m-d H:i:s', time() + 86400), $ts(0)]);
    $rstNew = (int)$pdo->lastInsertId();

    // 5. rate_limits (1d)
    $rlBuckets[] = "sak_db_$tag";
    $pdo->prepare('INSERT INTO rate_limits (bucket,subject,window_start,hits) VALUES (?,?,?,1)')
        ->execute(["sak_db_$tag", 'old', $ts(3)]);
    $pdo->prepare('INSERT INTO rate_limits (bucket,subject,window_start,hits) VALUES (?,?,?,1)')
        ->execute(["sak_db_$tag", 'new', gmdate('Y-m-d H:i:s')]);

    // 6. crash_reports (90d)
    $pdo->prepare("INSERT INTO crash_reports (fingerprint,kind,message,app_version,platform,first_seen_at,last_seen_at) VALUES (?,'ERR','old','1.0','android',?,?)")
        ->execute([hash('sha256', "co-$tag"), $ts(100), $ts(95)]);
    $crOld = (int)$pdo->lastInsertId();
    $crashIds[] = $crOld;
    $pdo->prepare("INSERT INTO crash_reports (fingerprint,kind,message,app_version,platform,first_seen_at,last_seen_at) VALUES (?,'ERR','new','1.0','android',?,?)")
        ->execute([hash('sha256', "cn-$tag"), $ts(1), $ts(1)]);
    $crNew = (int)$pdo->lastInsertId();
    $crashIds[] = $crNew;

    // 7. dm_media_orphans (1d)
    $dmOldFile = bin2hex(random_bytes(16)) . '.jpg';
    $dmNewFile = bin2hex(random_bytes(16)) . '.jpg';
    file_put_contents($tmpUploads . '/dm/' . $dmOldFile, 'old-dm');
    file_put_contents($tmpUploads . '/dm/' . $dmNewFile, 'new-dm');
    $pdo->prepare('INSERT INTO dm_media_uploads (filename,uploader_user_id,message_id,created_at) VALUES (?,?,NULL,?)')
        ->execute([$dmOldFile, $otherId, $ts(2)]);
    $dmIds[] = (int)$pdo->lastInsertId();
    $pdo->prepare('INSERT INTO dm_media_uploads (filename,uploader_user_id,message_id,created_at) VALUES (?,?,NULL,?)')
        ->execute([$dmNewFile, $otherId, gmdate('Y-m-d H:i:s')]);
    $dmIds[] = (int)$pdo->lastInsertId();

    // 8. quarantine_media (30d)
    $qOldName = bin2hex(random_bytes(16)) . '.mp4';
    $qNewName = bin2hex(random_bytes(16)) . '.mp4';
    $qDir = $tmpUploads . '/' . USTANOMI_REMOVED_DIR . '/videos';
    file_put_contents($qDir . '/' . $qOldName, 'old-q');
    touch($qDir . '/' . $qOldName, time() - (35 * 86400));
    file_put_contents($qDir . '/' . $qNewName, 'new-q');

    // 9. lead_addresses on CANCELLED lead (30d)
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,created_at,updated_at)
        VALUES (?,'+905550009004','CancOld','Elektrik','Konya','','CANCELLED',?,?)")
        ->execute([$keepCustId, $ts(35), $ts(35)]);
    $cancOldId = (int)$pdo->lastInsertId();
    $leadIds[] = $cancOldId;
    $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$cancOldId, 'Eski iptal adresi']);
    $pdo->prepare("INSERT INTO leads (owner_customer_id,phone,service_title,category,city,details,state,created_at,updated_at)
        VALUES (?,'+905550009004','CancNew','Elektrik','Konya','','CANCELLED',?,?)")
        ->execute([$keepCustId, $ts(5), $ts(5)]);
    $cancNewId = (int)$pdo->lastInsertId();
    $leadIds[] = $cancNewId;
    $pdo->prepare('INSERT INTO lead_addresses (lead_id, private_address) VALUES (?, ?)')->execute([$cancNewId, 'Taze iptal adresi']);

    // 10. deleted_job_records (1095d)
    $pdo->prepare('UPDATE service_requests SET updated_at = ? WHERE id = ?')->execute([$ts(1105), $paidOldJobId]);
    $pdo->prepare('UPDATE leads SET updated_at = ? WHERE id = ?')->execute([$ts(1105), $paidOldLeadId]);
    $pdo->prepare('UPDATE service_requests SET updated_at = ? WHERE id = ?')->execute([$ts(10), $paidFreshJobId]);
    $pdo->prepare('UPDATE leads SET updated_at = ? WHERE id = ?')->execute([$ts(10), $paidFreshLeadId]);

    $dry = retention_purge($pdo, $tmpUploads, false);
    $allRules = array_keys(RETENTION_DAYS);
    $dryAllGe1 = true;
    foreach ($allRules as $r) {
        if (($dry['counts'][$r] ?? 0) < 1) {
            $dryAllGe1 = false;
        }
    }
    $check('S-4 dry-run counts >= 1 for all 10 rules and mutates nothing',
        $dryAllGe1
        && (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE id=$audOld")->fetchColumn() === 1
        && is_file($tmpUploads . '/documents/' . $paidOldPhoto)
        && is_file($qDir . '/' . $qOldName),
        json_encode($dry));

    $app = retention_purge($pdo, $tmpUploads, true);
    clearstatcache();
    $check('S-4 apply deletes/scrubs all 10 aged entries while preserving all 10 fresh entries',
        (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE id=$audOld")->fetchColumn() === 0
        && (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE id=$audNew")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM admin_sessions WHERE id=$admSessOld")->fetchColumn() === 0
        && (int)$pdo->query("SELECT COUNT(*) FROM admin_sessions WHERE id=$admSessNew")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE id=$authOld")->fetchColumn() === 0
        && (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE id=$authNew")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM password_reset_tokens WHERE id=$rstOld")->fetchColumn() === 0
        && (int)$pdo->query("SELECT COUNT(*) FROM password_reset_tokens WHERE id=$rstNew")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM rate_limits WHERE bucket='sak_db_$tag' AND subject='old'")->fetchColumn() === 0
        && (int)$pdo->query("SELECT COUNT(*) FROM rate_limits WHERE bucket='sak_db_$tag' AND subject='new'")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM crash_reports WHERE id=$crOld")->fetchColumn() === 0
        && (int)$pdo->query("SELECT COUNT(*) FROM crash_reports WHERE id=$crNew")->fetchColumn() === 1
        && !is_file($tmpUploads . '/dm/' . $dmOldFile)
        && is_file($tmpUploads . '/dm/' . $dmNewFile)
        && !is_file($qDir . '/' . $qOldName)
        && is_file($qDir . '/' . $qNewName)
        && (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$cancOldId")->fetchColumn() === 0
        && (int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$cancNewId")->fetchColumn() === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM service_requests WHERE id=$paidOldJobId")->fetchColumn() === 1
        && $pdo->query("SELECT title FROM service_requests WHERE id=$paidOldJobId")->fetchColumn() === ''
        && !is_file($tmpUploads . '/documents/' . $paidOldPhoto)
        && $pdo->query("SELECT title FROM service_requests WHERE id=$paidFreshJobId")->fetchColumn() === 'Taze Ödenmiş'
        && is_file($tmpUploads . '/documents/' . $paidFreshPhoto),
        json_encode($app));

    $app2 = retention_purge($pdo, $tmpUploads, true);
    $check('S-4 second apply is idempotent (total=0)', ($app2['total'] ?? -1) === 0, json_encode($app2));
} finally {
    // FK-safe cleanup so subsequent run-all.sh tests see a clean DB.
    if ($leadIds !== []) {
        $lIn = implode(',', $leadIds);
        $pdo->exec("DELETE FROM lead_addresses WHERE lead_id IN ($lIn)");
        $pdo->exec("DELETE FROM pro_offers WHERE lead_id IN ($lIn)");
        $pdo->exec("DELETE FROM uploaded_documents WHERE lead_id IN ($lIn)");
    }
    if ($reqIds !== []) {
        $rIn = implode(',', $reqIds);
        $pdo->exec("DELETE FROM uploaded_documents WHERE service_request_id IN ($rIn)");
        $pdo->exec("DELETE FROM escrow_transactions WHERE service_request_id IN ($rIn)");
    }
    if ($userIds !== []) {
        $uIn = implode(',', $userIds);
        $pdo->exec("DELETE FROM uploaded_documents WHERE uploader_user_id IN ($uIn)");
        $pdo->exec("DELETE FROM user_kyc_identities WHERE user_id IN ($uIn)");
        $pdo->exec("DELETE FROM auth_sessions WHERE user_id IN ($uIn)");
        $pdo->exec("DELETE FROM password_reset_tokens WHERE user_id IN ($uIn)");
        $pdo->exec("DELETE FROM dm_media_uploads WHERE uploader_user_id IN ($uIn)");
    }
    if ($leadIds !== []) {
        $pdo->exec('DELETE FROM leads WHERE id IN (' . implode(',', $leadIds) . ')');
    }
    if ($reqIds !== []) {
        $pdo->exec('DELETE FROM service_requests WHERE id IN (' . implode(',', $reqIds) . ')');
    }
    if ($adminIds !== []) {
        $aIn = implode(',', $adminIds);
        $pdo->exec("DELETE FROM admin_sessions WHERE admin_user_id IN ($aIn)");
        $pdo->exec("DELETE FROM admin_users WHERE id IN ($aIn)");
    }
    if ($auditIds !== []) {
        $pdo->exec('DELETE FROM security_audit_logs WHERE id IN (' . implode(',', $auditIds) . ')');
    }
    if ($crashIds !== []) {
        $pdo->exec('DELETE FROM crash_reports WHERE id IN (' . implode(',', $crashIds) . ')');
    }
    foreach ($rlBuckets as $b) {
        $pdo->prepare('DELETE FROM rate_limits WHERE bucket = ?')->execute([$b]);
    }
    if ($userIds !== []) {
        $pdo->exec('DELETE FROM users WHERE id IN (' . implode(',', $userIds) . ')');
    }
    putenv($oldIdHashKey === false ? 'USTANOMI_ID_HASH_KEY' : "USTANOMI_ID_HASH_KEY=$oldIdHashKey");
    $rmTree($tmpUploads);
}

exit($failures === 0 ? 0 : 1);
