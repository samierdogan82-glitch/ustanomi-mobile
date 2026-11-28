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
enforce_waf_rate_limit('send_otp', 5, 300);

$phone        = preg_replace('/[^0-9+]/', '', (string)($payload['phone'] ?? ''));
$serviceTitle = trim((string)($payload['serviceTitle'] ?? ''));
$category     = trim((string)($payload['category'] ?? 'Genel Tadilat'));

if (mb_strlen($phone) < 10 || mb_strlen($serviceTitle) < 3) {
    json_response([
        'status'  => 'error',
        'message' => 'Geçerli bir telefon numarası (+90 5XX...) ve iş başlığı giriniz.',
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
    'service_title' => mb_substr($serviceTitle, 0, 180),
    'category'      => mb_substr($category, 0, 80),
    'expires_at'    => time() + 300,
];

if ($reviewCode === null) {
    // SMS dispatch goes here once the gateway is wired; review accounts skip it.
    log_security_audit('OTP_DISPATCHED', 'LEAD_PHONE', substr($phone, -4), ['category' => e($category)]);
} else {
    log_security_audit('OTP_REVIEW_ACCOUNT', 'LEAD_PHONE', substr($phone, -4), ['category' => e($category)]);
}

json_response([
    'status'  => 'ok',
    'message' => '6 haneli SMS doğrulama kodu telefonunuza gönderildi.',
]);
