<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/otp-login.php';
require_once __DIR__ . '/../includes/consent.php';
require_once __DIR__ . '/../includes/sms/otp_rate_limit.php';
require_once __DIR__ . '/../includes/auth-sessions.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['verified' => false, 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('verify_otp', 8, 300);

$phone = otp_mobile_e164($payload['phone'] ?? null);
if ($phone === null) {
    json_response(['status'=>'error', 'verified'=>false, 'errorCode'=>'INVALID_PHONE',
        'message'=>'Geçerli bir Türkiye cep telefonu numarası (+90 5XX...) girin.'], 400);
}
$otp          = trim((string)($payload['otp'] ?? ''));
$serviceTitle = mask_phone_numbers(trim((string)($payload['serviceTitle'] ?? '')));

$pending = $_SESSION['_pending_otp'] ?? null;
if (!is_array($pending) || time() >= (int)($pending['expires_at'] ?? 0)) {
    json_response([
        'leadId'   => 0,
        'verified' => false,
        'message'  => 'Doğrulama kodunun süresi doldu. Lütfen yeni kod isteyin.',
    ], 400);
}

// 18+ gate and terms/KVKK acceptance: a verified phone is also the sign-up,
// so the consent must arrive with the code. Checked before the code so a
// stale app never burns a valid OTP on a request we refuse anyway.
$consent = validate_signup_consent($payload);
if ($consent['errors'] !== []) {
    if ($consent['underage']) {
        log_security_audit('UNDERAGE_SIGNUP_BLOCKED', 'LEAD_PHONE', substr($phone, -4));
    } else {
        log_security_audit('CONSENT_MISSING', 'LEAD_PHONE', substr($phone, -4), ['fields' => array_keys($consent['errors'])]);
    }
    json_response(consent_error_payload($consent['errors'], ['leadId' => 0, 'verified' => false]), 400);
}

$phoneHash = hash('sha256', $phone);
$otpHash   = hash('sha256', $otp);

// A pending review OTP is accepted only while the phone is still allow-listed
// and the typed code is the configured one; the fixed code never works for
// any other phone.
$codeOk = !empty($pending['review'])
    ? review_login_allowed($phone, $otp)
    : hash_equals((string)($pending['code_hash'] ?? ''), $otpHash);

if (!hash_equals((string)($pending['phone_hash'] ?? ''), $phoneHash) || !$codeOk) {
    log_security_audit('OTP_VERIFY_FAILED', 'LEAD_PHONE', substr($phone, -4));
    $attempts = (int)($pending['attempts'] ?? 0) + 1;
    if (otp_verify_attempts_exceeded($attempts)) {
        unset($_SESSION['_pending_otp']);
        log_security_audit('OTP_LOCKED', 'LEAD_PHONE', substr($phone, -4));
        json_response([
            'leadId'    => 0,
            'verified'  => false,
            'errorCode' => 'OTP_LOCKED',
            'message'   => 'Çok fazla hatalı deneme. Lütfen yeni kod isteyin veya destek ekibiyle iletişime geçin.',
        ], 429);
    }
    $_SESSION['_pending_otp']['attempts'] = $attempts;
    json_response([
        'leadId'   => 0,
        'verified' => false,
        'message'  => 'Girilen SMS doğrulama kodu hatalı.',
    ], 401);
}

unset($_SESSION['_pending_otp']);

// A verified phone IS the sign-in: find or create the customer that owns this
// phone and open a session for them. A session that already belongs to that
// same user is kept; one that belongs to someone else (a stale cookie, a
// shared device) is replaced, so the consent and the lead below land on the
// account that proved the phone.
$pdo = db();
$refreshToken = null; // issued only when this request signs someone in
$e164 = $phone;
$sessionUser = (int)($_SESSION['user_id'] ?? 0);
// No oldest-account fallback. An unproven legacy association must be
// reviewed, even if the device already carries a cookie for that account.
$find = $pdo->prepare('SELECT id, role, is_active, is_suspended, suspended_reason, phone_otp_verified
    FROM users WHERE phone = :p LIMIT 2');
$find->execute([':p' => $e164]);
$matches = $find->fetchAll();
$existing = $matches[0] ?? null;
if (count($matches) === 1 && $existing && user_is_suspended($existing) && (int)$existing['id'] !== $sessionUser) {
    // Never disclose another account's suspension reason when phone ownership is unverified (Q-1).
    $reason = (int)$existing['phone_otp_verified'] === 1 ? ($existing['suspended_reason'] ?? null) : null;
    log_security_audit('OTP_LOGIN_SUSPENDED', 'USER', (string)$existing['id']);
    respond_account_suspended($reason, null, ['leadId' => 0, 'verified' => false]);
}
if (count($matches) > 1 || ($existing && (!(int)$existing['is_active'] || !(int)$existing['phone_otp_verified']))) {
    log_security_audit('PHONE_REVIEW_REQUIRED', 'LEAD_PHONE', substr($e164, -4), [
        'matches' => count($matches),
        'active'  => $existing ? (int)$existing['is_active'] : 0,
    ]);
    json_response(['verified'=>false, 'errorCode'=>'PHONE_REVIEW_REQUIRED',
        'message'=>'Bu numara için destek ekibiyle iletişime geçin.'], 409);
}
$sameUser = $existing && (int)$existing['id'] === $sessionUser;
if (!$sameUser) {
    if ($existing && user_is_suspended($existing)) {
        // A verified phone is not a sign-in for a suspended account.
        log_security_audit('OTP_LOGIN_SUSPENDED', 'USER', (string)$existing['id']);
        respond_account_suspended($existing['suspended_reason'] ?? null, null, ['leadId' => 0, 'verified' => false]);
    }
    if ($existing) {
        $ownerId   = (int)$existing['id'];
        $ownerRole = (string)$existing['role'];
    } else {
        try {
            $pdo->prepare(
                'INSERT INTO users (email, phone, phone_otp_verified, password_hash, full_name, role, is_verified_master, is_active, created_at)
                 VALUES (:email, :phone, 1, :hash, :name, "CUSTOMER", 0, 1, NOW())'
            )->execute([
                ':email' => phone_placeholder_email($phone),
                ':phone' => $e164,
                ':hash'  => unusable_password_hash(),
                ':name'  => phone_display_name($phone),
            ]);
        } catch (PDOException $ex) {
            if ((int)($ex->errorInfo[1] ?? 0) !== 1062) {
                throw $ex;
            }
            // Concurrent sign-up or a reserved address collision. Never
            // attach to another user on the strength of an email match.
            json_response(['verified'=>false, 'errorCode'=>'PHONE_CONFLICT',
                'message'=>'Giriş tamamlanamadı. Yeni kod isteyin veya destek ekibine ulaşın.'], 409);
        }
        $ownerId   = (int)$pdo->lastInsertId();
        $ownerRole = 'CUSTOMER';
        log_security_audit('OTP_USER_CREATED', 'USER', (string)$ownerId);
    }
    if ($sessionUser > 0 && $sessionUser !== $ownerId) {
        log_security_audit('OTP_ACCOUNT_SWITCHED', 'USER', (string)$ownerId, ['from' => $sessionUser]);
    }
    session_regenerate_id(true);
    $_SESSION = ['_session_initialized_at' => time()];
    $_SESSION['user_id']   = $ownerId;
    $_SESSION['user_role'] = $ownerRole;
    log_security_audit('OTP_LOGIN', 'USER', (string)$ownerId);
    $refreshToken = auth_session_issue($pdo, $ownerId, auth_device_label($_SERVER));
}
$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
record_user_consent($pdo, (int)$user['id'], consent_client_ip($_SERVER), $consent['values']['birthDate']);
log_security_audit('CONSENT_RECORDED', 'USER', (string)$user['id'], ['version' => USTANOMI_TERMS_VERSION]);

// send_otp.php purpose=login: a plain sign-in, no service request.
if (!empty($pending['login_only'])) {
    json_response([
        'leadId'       => 0,
        'verified'     => true,
        'userId'       => (int)$user['id'],
        'role'         => (string)$user['role'],
        'fullName'     => e((string)$user['full_name']),
        'needsConsent' => false,
        'lead'         => null,
        'message'      => 'Giriş yapıldı.',
        'refreshToken' => $refreshToken,
    ]);
}

$category = (string)($pending['category'] ?? 'Tadilat & Dekorasyon');
$title    = $serviceTitle !== '' ? $serviceTitle : (string)($pending['service_title'] ?? 'Tadilat Talebi');

$stmt = db()->prepare(
    'INSERT INTO leads (owner_customer_id, phone, service_title, category, city, details, urgency, verified, state, created_at)
     VALUES (:owner_id, :phone, :title, :category, :city, :details, :urgency, 1, :state, NOW())'
);
$stmt->execute([
    ':owner_id' => $user['id'],
    ':phone'    => mb_substr($phone, 0, 20),
    ':title'    => mb_substr($title, 0, 180),
    ':category' => mb_substr($category, 0, 80),
    ':city'     => 'Konya',
    ':details'  => mb_substr($title, 0, 500),
    ':urgency'  => 'Bu Hafta İçinde',
    ':state'    => 'OPEN_FOR_OFFERS',
]);

$leadId = (int)db()->lastInsertId();
log_security_audit('OTP_VERIFIED_LEAD_CREATED', 'LEAD', (string)$leadId);

json_response([
    'leadId'   => $leadId,
    'verified' => true,
    'userId'   => (int)$user['id'],
    'role'     => (string)$user['role'],
    'fullName' => e((string)$user['full_name']),
    'needsConsent' => false,
    'refreshToken' => $refreshToken,
    'lead'     => [
        'id'           => $leadId,
        'phone'        => '***' . e(substr($phone, -4)),
        'serviceTitle' => e($title),
        'category'     => e($category),
        'city'         => 'Konya',
        'verified'     => true,
        'status'       => 'OPEN_FOR_OFFERS',
    ],
    'message'  => 'Telefon doğrulandı ve hizmet talebiniz uzmanlara açıldı.',
]);
