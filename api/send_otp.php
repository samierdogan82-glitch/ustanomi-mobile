<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/otp-login.php';
require_once __DIR__ . '/../includes/sms/sender_factory.php';
require_once __DIR__ . '/../includes/sms/otp_rate_limit.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('send_otp', 5, 300);

$phone = otp_mobile_e164($payload['phone'] ?? null);
if ($phone === null) {
    json_response(['status'=>'error', 'verified'=>false, 'errorCode'=>'INVALID_PHONE',
        'message'=>'Geçerli bir Türkiye cep telefonu numarası (+90 5XX...) girin.'], 400);
}
$serviceTitle = mask_phone_numbers(trim((string)($payload['serviceTitle'] ?? '')));
$category = mask_phone_numbers(trim((string)($payload['category'] ?? 'Tadilat & Dekorasyon')));
// purpose=login: plain sign-in, no job title and no lead on verify. Without it
// this is the quote flow (verify_otp.php opens a lead with the title).
$loginOnly    = ($payload['purpose'] ?? '') === 'login';

if (!$loginOnly && mb_strlen($serviceTitle) < 3) {
    json_response([
        'status'  => 'error',
        'message' => 'Geçerli bir iş başlığı giriniz.',
    ], 400);
}

// Store reviewers (USTANOMI_REVIEW_PHONES) get the fixed USTANOMI_REVIEW_OTP
// and no SMS; everyone else a fresh random code. The code itself is never logged.
$reviewCode = review_otp_for($phone);
$otpCode    = $reviewCode ?? (string)random_int(100000, 999999);
$_SESSION['_pending_otp'] = [
    'phone_hash'    => hash('sha256', $phone),
    'code_hash'     => hash('sha256', $otpCode),
    'review'        => $reviewCode !== null,
    'login_only'    => $loginOnly,
    'service_title' => $loginOnly ? '' : mb_substr($serviceTitle, 0, 180),
    'category'      => mb_substr($category, 0, 80),
    'expires_at'    => time() + 300,
    'attempts'      => 0,
];

if ($reviewCode === null) {
    // Phone-keyed limit, independent of the IP-keyed enforce_waf_rate_limit()
    // above: stops one number being flooded with codes from many devices/IPs.
    try {
        $phoneHits = otp_phone_send_hit(db(), $phone);
    } catch (PDOException $e) {
        // Fail closed: without the counter a number could be flooded.
        error_log('rate_limits unavailable for ' . OTP_PHONE_SEND_BUCKET);
        unset($_SESSION['_pending_otp']);
        json_response(['status' => 'error', 'errorCode' => 'OTP_TEMPORARILY_UNAVAILABLE',
            'message' => 'Şu an kod gönderilemiyor. Lütfen biraz sonra tekrar deneyin.'], 503);
    }
    if ($phoneHits > OTP_PHONE_SEND_MAX) {
        unset($_SESSION['_pending_otp']);
        log_security_audit('OTP_PHONE_RATE_LIMITED', 'LEAD_PHONE', substr($phone, -4));
        json_response([
            'status'    => 'error',
            'errorCode' => 'OTP_PHONE_LOCKED',
            'message'   => 'Bu numara için çok fazla kod istendi. Lütfen daha sonra tekrar deneyin veya destek ekibiyle iletişime geçin.',
        ], 429);
    }

    // İYS (İleti Yönetim Sistemi) onayı yalnızca pazarlama SMS'i için gerekir
    // (docs/ROADMAP.md "SMS ile pazarlama/hatırlatma"); bu OTP akışına İYS
    // kontrolü eklenmez.
    try {
        $sent = sms_sender_from_env()->send($phone, '6 haneli Ustanomi doğrulama kodunuz: ' . $otpCode)->ok;
    } catch (Throwable) {
        $sent = false;
    }
    if (!$sent) {
        unset($_SESSION['_pending_otp']);
        log_security_audit('OTP_DISPATCH_FAILED', 'LEAD_PHONE', substr($phone, -4));
        json_response([
            'status'    => 'error',
            'errorCode' => 'SMS_SEND_FAILED',
            'message'   => 'SMS gönderilemedi, lütfen tekrar deneyin.',
        ], 502);
    }
    log_security_audit('OTP_DISPATCHED', 'LEAD_PHONE', substr($phone, -4));
} else {
    log_security_audit('OTP_REVIEW_ACCOUNT', 'LEAD_PHONE', substr($phone, -4));
}

json_response([
    'status'  => 'ok',
    'message' => '6 haneli SMS doğrulama kodu telefonunuza gönderildi.',
]);
