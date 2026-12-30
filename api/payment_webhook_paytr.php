<?php

declare(strict_types=1);

/**
 * PayTR bildirim URL (callback). Set this URL in PayTR Mağaza Paneli >
 * Destek & Kurulum > Ayarlar > Bildirim URL. PayTR POSTs a form
 * (merchant_oid, status, total_amount, hash, ...) and expects the plain text
 * "OK" and nothing else; it resends until it gets it, and duplicates are
 * normal. No session/login here.
 *
 * - bad hash            -> 400, not OK (forged or misconfigured)
 * - any handled outcome -> OK (incl. duplicate / unknown order, logged)
 * - database error      -> 500, not OK, so PayTR retries
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/payments/gateway_factory.php';
require_once __DIR__ . '/../includes/payments/paytr_callback.php';

function paytr_reply(string $text, int $code): never
{
    http_response_code($code);
    header('Content-Type: text/plain; charset=utf-8');
    echo $text;
    exit;
}

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    paytr_reply('POST only', 405);
}

try {
    load_env_file();
    validate_runtime_environment();
    enforce_waf_rate_limit('payment_webhook_paytr', 240, 60);
    $gateway = payment_gateway_from_env('paytr');
} catch (RuntimeException $e) {
    log_security_audit('PAYMENT_GATEWAY_NOT_CONFIGURED', 'ESCROW_WEBHOOK', null);
    paytr_reply('not configured', 503);
}

$rawBody = (string)file_get_contents('php://input', false, null, 0, 65536);
if ($rawBody === '' || !$gateway->verifyWebhookSignature($rawBody, $_SERVER)) {
    log_security_audit('WEBHOOK_HMAC_VERIFICATION_FAILED', 'ESCROW_WEBHOOK', null, ['provider' => 'PAYTR']);
    paytr_reply('bad hash', 400);
}

parse_str($rawBody, $post);
try {
    paytr_apply_callback(db(), $post, $gateway);
} catch (Throwable $e) {
    error_log('PAYTR_CALLBACK_RETRY: ' . get_debug_type($e));
    paytr_reply('retry', 500);
}
paytr_reply('OK', 200);
