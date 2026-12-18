<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/otp-login.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('auth_kyc', 10, 300);

$action = trim((string)($payload['action'] ?? 'login'));

// Pilot sign-up and recovery use verified SMS sign-in only. Do not look up
// an account, mint a reset token, change a password or issue a session here.
if (in_array($action, ['register_kyc', 'forgot_password_request', 'forgot_password_reset'], true)) {
    json_response([
        'status' => 'error', 'errorCode' => 'PILOT_OTP_ONLY',
        'message' => 'Bu işlem pilotta kapalı. Telefonunuza gelen doğrulama koduyla giriş yapın.',
    ], 403);
}

if ($action === 'login') {
    $email    = strtolower(trim((string)($payload['email'] ?? '')));
    $password = (string)($payload['password'] ?? '');

    if ($email === '' || $password === '') {
        json_response(['status' => 'error', 'message' => 'E-posta ve şifre giriniz.'], 400);
    }

    $stmt = db()->prepare(
        'SELECT u.id, u.email, u.password_hash, u.phone_otp_verified, u.full_name, u.role, u.is_verified_master, u.is_active, u.is_suspended,
                k.tckn_masked, k.kyc_status
         FROM users u
         LEFT JOIN user_kyc_identities k ON k.user_id = u.id
         WHERE u.email = :email
         LIMIT 1'
    );
    $stmt->execute([':email' => $email]);
    $user = $stmt->fetch();

    // Prevent timing user-enumeration by always verifying against a dummy bcrypt hash if user not found
    $dummyHash = '$2y$10$usesomesillystringfore7hnbRJHxXVLeakoG8K30oukPsA.ztMG';
    $targetHash = $user ? (string)$user['password_hash'] : $dummyHash;
    $passwordOk = password_verify($password, $targetHash);

    if (!$user || !$passwordOk || !(int)$user['is_active'] || user_is_suspended($user)
        || (int)$user['phone_otp_verified'] === 1
        || str_ends_with(strtolower((string)$user['email']), '@' . USTANOMI_PHONE_EMAIL_DOMAIN)) {
        log_security_audit('LOGIN_FAILED', 'USER');
        json_response(['status' => 'error', 'message' => 'E-posta veya şifre hatalı.'], 401);
    }

    session_regenerate_id(true);
    $_SESSION = ['_session_initialized_at' => time()];
    $_SESSION['user_id']   = (int)$user['id'];
    $_SESSION['user_role'] = (string)$user['role'];

    log_security_audit('LOGIN_SUCCESS', 'USER', (string)$user['id']);

    json_response([
        'status'     => 'ok',
        'userId'     => (int)$user['id'],
        'fullName'   => e((string)$user['full_name']),
        'role'       => e((string)$user['role']),
        'kycStatus'  => e((string)($user['kyc_status'] ?? 'UNVERIFIED')),
        'maskedTckn' => e((string)($user['tckn_masked'] ?? '')),
        'message'    => 'Güvenli oturum açıldı.',
    ]);
}

json_response(['status' => 'error', 'message' => 'Geçersiz kimlik doğrulama işlemi.'], 400);
