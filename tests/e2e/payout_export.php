<?php
declare(strict_types=1);

// Run only via isolated.py --scenario payout_export. No web server or provider credentials.
if (PHP_SAPI !== 'cli' || getenv('DB_HOST') !== '127.0.0.1' || getenv('DB_USER') !== 'pilot'
    || !preg_match('/^bank_fixture_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))
    || function_exists('curl_exec') || ini_get('allow_url_fopen')
    || getenv('PAYTR_MERCHANT_ID') || getenv('PAYTR_MERCHANT_KEY') || getenv('PAYTR_MERCHANT_SALT')
    || !in_array($argv[1] ?? '', ['eligible', 'missing', 'disputed'], true)) {
    exit(1);
}

require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/bank-eligibility.php';

$missing = $argv[1] === 'missing';
$pdo = db();
$pdo->beginTransaction();
$makeUser = static function (string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email,phone,password_hash,full_name,role)
        VALUES (?, '', '!', 'Fixture', ?)")->execute([$role . '@fixture.invalid', $role]);
    return (int)$pdo->lastInsertId();
};
$customer = $makeUser('CUSTOMER');
$master = $makeUser('MASTER');
$iban = 'TR330006100519786457841326';
$pdo->prepare("INSERT INTO pro_payout_profiles
    (user_id,legal_name,tax_id_hash,iban_encrypted,iban_masked,iban_last4,status,provider,
     sub_merchant_key,provider_acceptance_ref,provider_accepted_at,transfer_method)
    VALUES (?, 'Usta Bir Ltd', ?, ?, 'TR** **** 1326', '1326','ACTIVE','PAYTR',?, 'fixture', UTC_TIMESTAMP() - INTERVAL 1 DAY,'BANK_FILE')")
    ->execute([$master, hash('sha256', 'fixture'), $missing ? '' : encrypt_iban($iban), bin2hex(random_bytes(16))]);
$profile = $pdo->query("SELECT * FROM pro_payout_profiles WHERE user_id=$master")->fetch();
$binding = payout_live_binding($profile);
if ($binding === null) {
    throw new RuntimeException('Invalid fixture profile');
}

$admins = [];
foreach (['creator', 'approver'] as $role) {
    $pdo->prepare("INSERT INTO admin_users (email,password_hash,full_name,role,totp_enabled,is_active,created_at,role_changed_at)
        VALUES (?, '!', 'Fixture', 'FINANCE', 1, 1, NOW() - INTERVAL 2 DAY, NULL)")
        ->execute([$role . '@fixture.invalid']);
    $admins[] = (int)$pdo->lastInsertId();
}
$actor = $admins[1];
$session = bin2hex(random_bytes(32));
$pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,
    ip_address,user_agent,created_at,last_activity_at,expires_at)
    VALUES (?,?,?,1,'127.0.0.1','fixture',NOW(),NOW(),NOW() + INTERVAL 10 MINUTE)")
    ->execute([$actor, hash('sha256', $session), bin2hex(random_bytes(32))]);
$_COOKIE[admin_cookie_name()] = $session;

$items = [];
foreach ([100000, 20000] as $i => $gross) {
    $ref = "FIXTURE-$i";
    $pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,
        description,agreed_amount_cents,escrow_status,payout_binding)
        VALUES (?,?,?,'test','test','test','test','test',?,'CUSTOMER_APPROVED_RELEASED',?)")
        ->execute([$ref, $customer, $master, $gross, $binding]);
    $job = (int)$pdo->lastInsertId();
    $pdo->prepare("INSERT INTO escrow_transactions (service_request_id,provider,provider_reference,amount_cents,status,webhook_verified)
        VALUES (?,'PAYTR',?,?,'RELEASED_TO_MASTER',1)")->execute([$job, $ref, $gross]);
    $id = (int)$pdo->lastInsertId();
    $fee = intdiv($gross * 12, 100);
    $vat = intdiv($gross + 3, 6);
    $items[] = ['tx_id'=>$id, 'master_id'=>$master, 'gross_kurus'=>$gross, 'pro_net_kurus'=>$gross-$fee,
        'platform_fee_kurus'=>$fee, 'provider_fee_kurus'=>0, 'withheld_kurus'=>0, 'bank_net_kurus'=>$gross-$fee];
    $pdo->prepare("INSERT INTO payout_settlements
        (tx_id,master_id,tax_status,tax_evidence,accountant_ref,exemption_reason,service_invoice,commission_invoice,
         provider_statement,refund_kurus,gross_kurus,vat_kurus,base_kurus,platform_fee_kurus,provider_fee_kurus,
         rate_bps,withheld_kurus,bank_net_kurus,rule_version,recorded_by,idempotency_key)
        VALUES (?,?,'EXEMPT','fixture','fixture','fixture','fixture','fixture','fixture',0,?,?,?,?,0,0,0,?,'fixture',?,?)")
        ->execute([$id,$master,$gross,$vat,$gross-$vat,$fee,$gross-$fee,$admins[0],$ref]);
}
$pdo->prepare("INSERT INTO payout_batches (batch_code,idempotency_key,status,items_count,gross_kurus,pro_net_kurus,
    platform_fee_kurus,bank_net_kurus,items_json,created_by_admin_id,approved_by_admin_id,approved_at)
    VALUES ('EXPORT-FIXTURE','fixture-export-batch','APPROVED',2,120000,105600,14400,105600,?,?,?,NOW())")
    ->execute([json_encode($items, JSON_THROW_ON_ERROR), $admins[0], $actor]);
$batchId = (int)$pdo->lastInsertId();
$pdo->prepare('UPDATE escrow_transactions SET payout_batch_id=? WHERE id IN (?,?)')
    ->execute([$batchId, $items[0]['tx_id'], $items[1]['tx_id']]);

$disputed = $argv[1] === 'disputed';
if ($disputed) {
    $pdo->prepare("INSERT INTO payment_chargebacks
        (tx_id,case_ref,claimed_kurus,owner_id,batch_id,prior_refund_kurus,open_key)
        VALUES (?,'BANK-OPEN',100,?,?,0,'bank-test')")
        ->execute([$items[0]['tx_id'],$actor,$batchId]);
}

// The controller exits after sending its response. Inspect it in memory before rolling back.
$_GET = ['action'=>'payout_bank_file', 'batch_id'=>$batchId];
$_SERVER['REQUEST_METHOD'] = 'GET';
http_response_code(200);
ob_start();
register_shutdown_function(static function () use ($pdo, $batchId, $actor, $iban, $master, $missing, $disputed): void {
    $body = (string)ob_get_clean();
    $audit = $pdo->query("SELECT admin_user_id, after_json FROM admin_audit_log
        WHERE target_type='PAYOUT_BATCH' AND target_id='$batchId' AND action='PAYOUT_BANK_FILE_EXPORTED'")->fetchAll();
    $pdo->rollBack();
    $checks = [];
    if ($disputed) {
        $checks['open case blocks approved bank file and export audit'] = http_response_code() === 409 && !$audit
            && (json_decode($body,true)['error'] ?? '') === 'BANK_PAYOUT_NOT_ELIGIBLE';
    } elseif ($missing) {
        $error = json_decode($body, true);
        $checks['eligible profile without IBAN returns PAYOUT_PROFILE_MISSING 409'] =
            http_response_code() === 409 && ($error['error'] ?? '') === 'PAYOUT_PROFILE_MISSING'
            && ($error['master_ids'] ?? []) === [$master];
        $checks['failed export emits no export audit'] = !$audit;
    } else {
        $lines = preg_split('/\r?\n/', trim($body));
        $row = str_getcsv($lines[1] ?? '', ';');
        $checks['CSV contains decrypted fixture IBAN'] = http_response_code() === 200 && ($row[1] ?? '') === $iban;
        $checks['one pro one CSV row 1056,00'] = count($lines) === 2 && ($row[0] ?? '') === 'Usta Bir Ltd'
            && ($row[2] ?? '') === '1056,00';
        $event = json_decode($audit[0]['after_json'] ?? '{}', true);
        $checks['PAYOUT_BANK_FILE_EXPORTED recorded once with correct actor and totals'] =
            count($audit) === 1 && (int)$audit[0]['admin_user_id'] === $actor && ($event['transfers'] ?? null) === 1
            && ($event['net_kurus'] ?? null) === 105600 && ($event['batch_code'] ?? null) === 'EXPORT-FIXTURE'
            && ($event['download_count'] ?? null) === 1;
    }
    foreach ($checks as $label => $ok) {
        echo ($ok ? 'PASS ' : 'FAIL ') . $label . PHP_EOL;
    }
    if (in_array(false, $checks, true)) {
        exit(1);
    }
});
require __DIR__ . '/../../api/admin/finance.php';
