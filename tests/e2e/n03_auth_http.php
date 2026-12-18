<?php
declare(strict_types=1);

if (getenv('USTANOMI_ENV') !== 'test' || getenv('USTANOMI_SMS_PROVIDER') !== 'fake'
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    exit(2);
}
require_once __DIR__ . '/job_clients.php';
require_once __DIR__ . '/../../includes/admin-security.php';

function n03(string $label, bool $ok): void
{
    check('N03 ' . $label, $ok);
    if (!$ok) {
        exit(1);
    }
}

n03('normalized legacy OTP account reused', $cust->id === 1
    && $pdo->query('SELECT phone FROM users WHERE id=1')->fetchColumn() === $phones[0]);
n03('phone-less identities and deletion marker preserved',
    (int)$pdo->query("SELECT COUNT(*) FROM users WHERE phone=''")->fetchColumn() === 2
    && $pdo->query("SELECT phone FROM users WHERE id=5")->fetchColumn() === 'del_5');
n03('B7 all old reset sessions revoked, unrelated session untouched',
    (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE user_id=1 AND revoked_at IS NOT NULL
        AND revoked_reason='PASSWORD_RESET'")->fetchColumn() === 2
    && (int)$pdo->query('SELECT COUNT(*) FROM auth_sessions WHERE user_id=2 AND revoked_at IS NULL')->fetchColumn() === 1);
n03('pending reset token invalidated', (int)$pdo->query('SELECT COUNT(*) FROM password_reset_tokens
    WHERE used_at IS NULL AND expires_at>UTC_TIMESTAMP()')->fetchColumn() === 0);
foreach ([$phones[0]=>1062, '05550000101'=>3819, '+12125550123'=>3819] as $number=>$expected) {
    try {
        $pdo->prepare("INSERT INTO users(email,phone,password_hash,full_name) VALUES('dup@test.invalid',?,'!','Test')")
            ->execute([$number]);
        n03('invalid or duplicate phone must fail', false);
    } catch (PDOException $e) {
        $sqlCode = (int)$e->errorInfo[1];
        n03('database uniqueness or format enforced',
            $expected === 3819 ? in_array($sqlCode, [3819, 4025], true) : $sqlCode === $expected);
    }
}

$count = (int)$pdo->query('SELECT COUNT(*) FROM users')->fetchColumn();
foreach (['login','register_kyc','forgot_password_request','forgot_password_reset'] as $action) {
    [$status, $result] = $cust->req('POST','/api/auth_kyc.php', ['action'=>$action,'phone'=>$phones[0]]);
    n03($action . ' disabled', $status === 403 && $result['errorCode'] === 'PILOT_OTP_ONLY');
}
n03('no new credentials or tokens', (int)$pdo->query('SELECT COUNT(*) FROM users')->fetchColumn() === $count
    && (int)$pdo->query('SELECT COUNT(*) FROM password_reset_tokens')->fetchColumn() === 2);
foreach (['send_otp','verify_otp'] as $endpoint) {
    foreach (['+15551234567','+902121234567','+905321234567x'] as $invalid) {
        [$status, $result] = $cust->req('POST', '/api/' . $endpoint . '.php', ['phone'=>$invalid,'purpose'=>'login']);
        n03($endpoint . ' rejects invalid phone', $status === 400 && $result['errorCode'] === 'INVALID_PHONE');
    }
}
[$code] = $cust->req('POST','/api/send_otp.php', ['phone'=>'0555 000 01 04','purpose'=>'login']);
n03('national form accepted', $code === 200);
[$code, $result] = $cust->req('POST','/api/verify_otp.php', ['phone'=>$phones[3], 'otp'=>$otp,
    'ageConfirmed'=>true,'termsVersion'=>USTANOMI_TERMS_VERSION]);
n03('unverified historical association never signs in', $code === 409 && $result['errorCode'] === 'PHONE_REVIEW_REQUIRED');
n03('D-3 PHONE_REVIEW_REQUIRED writes last-4 audit',
    $pdo->query("SELECT target_id FROM security_audit_logs WHERE action='PHONE_REVIEW_REQUIRED' ORDER BY id DESC LIMIT 1")->fetchColumn() === substr($phones[3], -4));
[$code, $me] = $cust->req('GET','/api/me.php');
n03('no account switch on conflict', $code === 200 && (int)($me['user']['id'] ?? $me['id']) === $cust->id);
foreach (glob(getenv('E2E_TMP') . '/sess_*') ?: [] as $session) {
    $data = file_get_contents($session);
    if (str_contains($data, '_otp_verified_phone') || str_contains($data, $phones[0])) {
        n03('plaintext session phone', false);
    }
}
n03('L5 session files checked', count(glob(getenv('E2E_TMP') . '/sess_*') ?: []) > 0);

// N03-PAROLA: legacy password login is closed on auth_kyc.php (403 PILOT_OTP_ONLY);
// admin/auth.php stays open and enforces pseudonymized per-email rate limits.
$syntheticPassword = bin2hex(random_bytes(16));
$pdo->prepare('UPDATE users SET password_hash=? WHERE id=?')
    ->execute([password_hash($syntheticPassword, PASSWORD_DEFAULT), $cust->id]);
[$code, $loginRes] = $cust->req('POST','/api/auth_kyc.php',['action'=>'login','email'=>'905550000101@phone.ustanomi.invalid',
    'password'=>$syntheticPassword]);
n03('OTP account cannot use password login', $code === 403 && ($loginRes['errorCode'] ?? '') === 'PILOT_OTP_ONLY');
$email = 'audit-user@example.invalid';
[$appCode, $appRes] = $cust->req('POST','/api/auth_kyc.php',['action'=>'login','email'=>$email,'password'=>bin2hex(random_bytes(16))]);
n03('legacy password login closed for email accounts too', $appCode === 403 && ($appRes['errorCode'] ?? '') === 'PILOT_OTP_ONLY');
[$code] = $cust->req('POST','/api/admin/auth.php',['action'=>'login','email'=>$email,'password'=>bin2hex(random_bytes(16))]);
n03('admin failed login recorded', $code === 401);
$target = $pdo->query("SELECT target_id FROM admin_audit_log WHERE action='ADMIN_LOGIN_FAILED' ORDER BY id DESC LIMIT 1")->fetchColumn();
n03('admin login pseudonym', $target !== $email && $target === admin_login_target(strtoupper($email)));
n03('no user email in audit', (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE action='LOGIN_FAILED'")->fetchColumn() === 0);
for ($i=0; $i<4; ++$i) {
    admin_audit(null, 'ADMIN_TOTP_FAILED', 'ADMIN_EMAIL', $target, null, null, '');
}
$_SERVER['REMOTE_ADDR'] = '192.0.2.1';
n03('shared admin email counter across IPs', admin_login_rate_limited($email)
    && !admin_login_rate_limited('another@example.invalid'));

// N03-DESTEK + D-1/D-4: admin queue, SUPER_ADMIN permission gate, active-escrow guard, verify_owner / release_phone
$mkAdmin = static function (string $email, string $role) use ($pdo, $base): callable {
    $pdo->prepare("INSERT INTO admin_users (email,password_hash,full_name,role,is_active) VALUES (?,'disabled',?,?,1)")
        ->execute([$email, $role, $role]);
    $aid = (int)$pdo->lastInsertId();
    $tok = bin2hex(random_bytes(32));
    $csrf = bin2hex(random_bytes(32));
    $pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at)
        VALUES (?,?,?,1,'127.0.0.1','e2e',NOW(),NOW(),NOW()+INTERVAL 12 HOUR)")
        ->execute([$aid, hash('sha256', $tok), $csrf]);
    return static function (string $method, string $qs, ?array $body = null) use ($base, $tok, $csrf): array {
        $ch = curl_init($base . '/api/admin/users.php' . $qs);
        $headers = ['Content-Type: application/json', 'X-Admin-CSRF: ' . $csrf];
        curl_setopt_array($ch, [
            CURLOPT_CUSTOMREQUEST  => $method,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_COOKIE         => 'ust_admin=' . $tok,
            CURLOPT_HTTPHEADER     => $headers,
            CURLOPT_TIMEOUT        => 10,
        ]);
        if ($body !== null) {
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_THROW_ON_ERROR));
        }
        $raw = (string)curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        return [$code, json_decode($raw, true)];
    };
};

$modCall = $mkAdmin('mod-phone-review@example.invalid', 'MODERATOR');
$superCall = $mkAdmin('super-phone-review@example.invalid', 'SUPER_ADMIN');

[$qCode, $queue] = $modCall('GET', '?action=phone_review_queue');
$qIds = array_map(static fn(array $r): int => (int)$r['id'], $queue['rows'] ?? []);
n03('admin phone_review_queue lists unverified row', $qCode === 200 && in_array(2, $qIds, true));

// D-4: MODERATOR cannot invoke resolve_phone_review (403)
[$mCode] = $modCall('POST', '', [
    'action'     => 'resolve_phone_review',
    'user_id'    => 2,
    'resolution' => 'release_phone',
    'reason'     => 'Yetkisiz rol denemesi.',
]);
n03('D-4 MODERATOR refused on resolve_phone_review', $mCode === 403);

// D-1: Active escrow blocks release_phone with 409 and keeps phone intact
$pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,created_at)
    VALUES ('E2E-D1-HOLD',2,NULL,'Elektrik','Konya','Selçuklu','Açık iş','Açık ödeme',50000,'FUNDS_HELD_IN_POOL',UTC_TIMESTAMP())")->execute();
$d1JobId = (int)$pdo->lastInsertId();
[$d1Code, $d1Body] = $superCall('POST', '', [
    'action'     => 'resolve_phone_review',
    'user_id'    => 2,
    'resolution' => 'release_phone',
    'reason'     => 'Aktif iş kontrolü denemesi.',
]);
n03('D-1 active escrow blocks release_phone with 409', $d1Code === 409
    && ($d1Body['error'] ?? '') === 'ACTIVE_ESCROW_BLOCKS_DELETION'
    && $pdo->query('SELECT phone FROM users WHERE id=2')->fetchColumn() === $phones[3]);
$pdo->prepare('DELETE FROM service_requests WHERE id=?')->execute([$d1JobId]);

// Release unproven phone on user 2 as SUPER_ADMIN so real OTP owner ($phones[3]) can sign in cleanly.
[$rCode, $rBody] = $superCall('POST', '', [
    'action'     => 'resolve_phone_review',
    'user_id'    => 2,
    'resolution' => 'release_phone',
    'reason'     => 'Kullanıcı doğrulandı; eski kayıt numarası serbest bırakıldı.',
]);
n03('admin resolve_phone_review release_phone succeeds', $rCode === 200 && !empty($rBody['success'])
    && $pdo->query('SELECT phone FROM users WHERE id=2')->fetchColumn() === '');

$releasedClient = new AppClient($base);
$releasedClient->login($phones[3], $otp);
n03('real OTP owner signs in cleanly after phone release', $releasedClient->id > 2
    && (int)$pdo->query('SELECT phone_otp_verified FROM users WHERE id=' . $releasedClient->id)->fetchColumn() === 1);

// verify_owner repairs an active OTP account whose phone_otp_verified stayed 0.
$pdo->prepare("INSERT INTO users (email,phone,phone_otp_verified,password_hash,full_name,role,is_active,created_at)
    VALUES ('905550000199@phone.ustanomi.invalid','+905550000199',0,'!','Repair Target','CUSTOMER',1,NOW())")->execute();
$repairId = (int)$pdo->lastInsertId();
[$vCode, $vBody] = $superCall('POST', '', [
    'action'     => 'resolve_phone_review',
    'user_id'    => $repairId,
    'resolution' => 'verify_owner',
    'reason'     => 'Destek görüşmesinde sahiplik doğrulandı; audit onarımı.',
]);
n03('admin resolve_phone_review verify_owner verifies account and writes audit', $vCode === 200 && !empty($vBody['success'])
    && (int)$pdo->query("SELECT phone_otp_verified FROM users WHERE id=$repairId")->fetchColumn() === 1
    && (int)$pdo->query("SELECT COUNT(*) FROM admin_audit_log WHERE action='USER_PHONE_REVIEW_VERIFIED' AND target_id='$repairId'")->fetchColumn() === 1
    && (int)$pdo->query("SELECT COUNT(*) FROM security_audit_logs WHERE action='OTP_USER_CREATED' AND target_id='$repairId'")->fetchColumn() >= 1);

// K3-1: unmatched_professions reports active MASTER pros outside the catalog
$pdo->prepare("INSERT INTO users (email,phone,password_hash,full_name,role,is_active,is_suspended,created_at)
    VALUES ('legacy-pro@example.invalid','','!','Eski Usta','MASTER',1,0,NOW())")->execute();
$legacyProId = (int)$pdo->lastInsertId();
$pdo->prepare("INSERT INTO pro_social_profiles (user_id,handle,profession_title,city,district)
    VALUES (?,'eski_usta','Serbest Eski Baslik','Konya','Selçuklu')")->execute([$legacyProId]);
[$uCode, $uBody] = $modCall('GET', '?action=unmatched_professions');
$uIds = array_map(static fn(array $r): int => (int)$r['id'], $uBody['rows'] ?? []);
n03('K3-1 admin unmatched_professions lists non-catalog MASTER', $uCode === 200 && in_array($legacyProId, $uIds, true));
