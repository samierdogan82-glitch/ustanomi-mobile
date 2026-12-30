<?php

declare(strict_types=1);

require_once __DIR__ . '/payment_gateway.php';
require_once __DIR__ . '/paytr_amounts.php';

/**
 * PayTR iFrame API (https://dev.paytr.com/iframe-api). Hosted payment page:
 * initializeCheckout() gets a token and answers requiresAction with the
 * iframe URL; funds are confirmed only by the callback (bildirim URL), never
 * by the customer landing on okUrl.
 *
 * All hash/request builders below are pure functions so they are tested
 * without a network call; only $post (default: paytr_http_post_form) talks
 * to PayTR. There is no separate sandbox host: test_mode=1 on the live
 * endpoints, which is the default here (PAYTR_TEST_MODE must be exactly "0"
 * to move real money).
 */

const PAYTR_TOKEN_MINUTES = 30;
const PAYTR_TOKEN_URL  = 'https://www.paytr.com/odeme/api/get-token';
const PAYTR_IFRAME_URL = 'https://www.paytr.com/odeme/guvenli/';
const PAYTR_REFUND_URL = 'https://www.paytr.com/odeme/iade';
const PAYTR_STATUS_URL = 'https://www.paytr.com/odeme/durum-sorgu';

/** base64(HMAC-SHA256(message . salt, key)), the scheme every PayTR call uses. */
function paytr_sign(string $message, string $salt, string $key): string
{
    return base64_encode(hash_hmac('sha256', $message . $salt, $key, true));
}

/** merchant_oid: alphanumeric only, max 64 (our ids contain dashes). */
function paytr_merchant_oid(string $transactionId): string
{
    return substr((string)preg_replace('/[^A-Za-z0-9]/', '', $transactionId), 0, 64);
}

/** Refund API wants a decimal TL string ("10.25"), not kuruş. */
function paytr_kurus_to_decimal(int $kurus): string
{
    $kurus = max(0, $kurus);
    return intdiv($kurus, 100) . '.' . str_pad((string)($kurus % 100), 2, '0', STR_PAD_LEFT);
}

/** Callback hash: merchant_oid . salt . status . total_amount (salt in the middle). */
function paytr_callback_hash(string $merchantOid, string $status, string $totalAmount, string $salt, string $key): string
{
    return base64_encode(hash_hmac('sha256', $merchantOid . $salt . $status . $totalAmount, $key, true));
}

/** Verifies a callback's form fields (merchant_oid, status, total_amount, hash). */
function paytr_verify_callback(array $post, string $salt, string $key): bool
{
    foreach (['hash', 'merchant_oid', 'status', 'total_amount'] as $field) {
        if (!is_string($post[$field] ?? null)) {
            return false;
        }
    }
    if (!preg_match('/\A[A-Za-z0-9]{1,64}\z/', $post['merchant_oid'])
        || !preg_match('/\A[0-9]{1,16}\z/', $post['total_amount'])
        || !in_array($post['status'], ['success','failed'], true)) {
        return false;
    }
    $hash = $post['hash'];
    if ($hash === '' || $key === '' || $salt === '') {
        return false;
    }
    $expected = paytr_callback_hash(
        (string)($post['merchant_oid'] ?? ''),
        (string)($post['status'] ?? ''),
        (string)($post['total_amount'] ?? ''),
        $salt,
        $key,
    );
    return hash_equals($expected, $hash);
}

/** Form POST; null means the request failed (network/TLS/timeout). */
function paytr_http_post_form(string $url, array $fields): ?string
{
    $ch = curl_init($url);
    if ($ch === false) {
        return null;
    }
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_POST           => true,
        CURLOPT_POSTFIELDS     => http_build_query($fields),
        CURLOPT_CONNECTTIMEOUT => 5,
        CURLOPT_TIMEOUT        => 20,
    ]);
    $result = curl_exec($ch);
    $failed = $result === false || curl_errno($ch) !== 0 || curl_getinfo($ch, CURLINFO_RESPONSE_CODE) !== 200;
    curl_close($ch);
    return $failed ? null : (string)$result;
}

final class PaytrGateway implements PaymentGateway
{
    /** @var callable(string, array<string, string>): ?string */
    private $post;

    public function __construct(
        private readonly string $merchantId,
        private readonly string $merchantKey,
        private readonly string $merchantSalt,
        private readonly bool $testMode = true,
        ?callable $post = null,
    ) {
        if ($merchantId === '' || $merchantKey === '' || $merchantSalt === '') {
            throw new RuntimeException('PAYTR_CREDENTIALS_MISSING');
        }
        $this->post = $post ?? 'paytr_http_post_form';
    }

    /** PAYTR_MERCHANT_ID / _KEY / _SALT required; PAYTR_TEST_MODE must be exactly "0" for live money. */
    public static function fromEnv(): self
    {
        return new self(
            trim((string)(getenv('PAYTR_MERCHANT_ID') ?: '')),
            (string)(getenv('PAYTR_MERCHANT_KEY') ?: ''),
            (string)(getenv('PAYTR_MERCHANT_SALT') ?: ''),
            getenv('PAYTR_TEST_MODE') !== '0',
        );
    }

    /** get-token POST fields (pure). Field set and hash order per dev.paytr.com iframe-api-1-adim. */
    public function buildTokenRequest(string $merchantOid, int $amountKurus, CheckoutBuyer $buyer): array
    {
        $basket = base64_encode((string)json_encode([[
            mb_substr($buyer->itemTitle !== '' ? $buyer->itemTitle : 'Hizmet', 0, 100),
            paytr_kurus_to_decimal($amountKurus),
            1,
        ]]));
        $f = [
            'merchant_id'       => $this->merchantId,
            'user_ip'           => substr($buyer->ip, 0, 39),
            'merchant_oid'      => $merchantOid,
            'email'             => substr($buyer->email, 0, 100),
            'payment_amount'    => (string)$amountKurus,
            'user_basket'       => $basket,
            'no_installment'    => '0',
            'max_installment'   => '0',
            'currency'          => 'TL',
            'test_mode'         => $this->testMode ? '1' : '0',
        ];
        $hashStr = $f['merchant_id'] . $f['user_ip'] . $f['merchant_oid'] . $f['email'] . $f['payment_amount']
            . $f['user_basket'] . $f['no_installment'] . $f['max_installment'] . $f['currency'] . $f['test_mode'];
        return $f + [
            'paytr_token'       => paytr_sign($hashStr, $this->merchantSalt, $this->merchantKey),
            'user_name'         => mb_substr($buyer->name !== '' ? $buyer->name : 'Ustanomi Kullanıcısı', 0, 60),
            'user_address'      => mb_substr($buyer->address !== '' ? $buyer->address : 'Türkiye', 0, 400),
            'user_phone'        => substr($buyer->phone, 0, 20),
            'merchant_ok_url'   => $buyer->okUrl,
            'merchant_fail_url' => $buyer->failUrl,
            'timeout_limit'     => (string)PAYTR_TOKEN_MINUTES,
            'debug_on'          => $this->testMode ? '1' : '0',
            'lang'              => 'tr',
        ];
    }

    public function initializeCheckout(string $transactionId, int $amountKurus, ?CheckoutBuyer $buyer = null): CheckoutIntent
    {
        if ($buyer === null) {
            return CheckoutIntent::failure('PAYTR_BUYER_REQUIRED');
        }
        $oid = paytr_merchant_oid($transactionId);
        if ($oid === '' || $amountKurus <= 0) {
            return CheckoutIntent::failure('PAYTR_INVALID_ORDER');
        }
        $res = $this->decode(($this->post)(PAYTR_TOKEN_URL, $this->buildTokenRequest($oid, $amountKurus, $buyer)));
        if (($res['status'] ?? '') !== 'success' || !is_string($res['token'] ?? null) || $res['token'] === '') {
            return CheckoutIntent::failure('PAYTR_TOKEN_FAILED: ' . (string)($res['reason'] ?? 'no response'));
        }
        return CheckoutIntent::requiresAction($oid, PAYTR_IFRAME_URL . rawurlencode($res['token']));
    }

    /** @return array<string,mixed> Status API response for this order only. */
    private function queryOrder(string $providerReference): array
    {
        return $this->decode(($this->post)(PAYTR_STATUS_URL, [
            'merchant_id'  => $this->merchantId,
            'merchant_oid' => $providerReference,
            'paytr_token'  => paytr_sign($this->merchantId . $providerReference, $this->merchantSalt, $this->merchantKey),
        ]));
    }

    /** Recover only from a complete, matching status response. Never guess from the amount alone. */
    public function refundStatus(string $oid, int $kurus, string $reference, int $collected, bool $legacy): ?string
    {
        $res = $this->queryOrder($oid);
        if (($res['status'] ?? '') !== 'success' || ($res['merchant_oid'] ?? $oid) !== $oid
            || !in_array($res['currency'] ?? null, ['TL', 'TRY'], true)
            || !in_array($res['test_mode'] ?? null, $this->testMode ? ['1',1] : ['0',0], true)
            || paytr_decimal_kurus($res['payment_total'] ?? null) !== $collected
            || !is_array($res['returns'] ?? null) || !array_is_list($res['returns'])) {
            throw new RuntimeException('REFUND_STATUS_UNKNOWN');
        }
        if ($res['returns'] === [] && ($res['reference_no'] ?? '') === '') {
            return null;
        }
        // One refund decision per job. Extra/unidentifiable returns require reconciliation.
        if (count($res['returns']) === 1 && is_array($row = $res['returns'][0])
            && paytr_decimal_kurus($row['return_amount'] ?? $row['amount'] ?? null) === $kurus) {
            $ref = $row['reference_no'] ?? $res['reference_no'] ?? '';
            if ($ref === $reference) {
                return $reference;
            }
            $number = $row['return_ref_num'] ?? '';
            if ($legacy && $ref === '' && is_string($number) && preg_match('/^[a-zA-Z0-9-]{1,64}$/D', $number)) {
                return $number;
            }
        }
        throw new RuntimeException('REFUND_STATUS_CONFLICT');
    }

    public function verifiedInstallments(string $reference, int $price, int $paid): ?int
    {
        $reply = $this->queryOrder($reference);
        if (($reply['status'] ?? '') !== 'success' || ($reply['merchant_oid'] ?? $reference) !== $reference
            || !in_array($reply['currency'] ?? null, ['TL','TRY'], true)
            || !in_array($reply['test_mode'] ?? null, $this->testMode ? ['1',1] : ['0',0], true)
            || !isset($reply['payment_amount'], $reply['payment_total'], $reply['taksit'])
            || paytr_decimal_kurus($reply['payment_amount']) === null || paytr_decimal_kurus($reply['payment_total']) === null) {
            throw new RuntimeException('PAYTR_INSTALLMENT_QUERY_FAILED');
        }
        return paytr_verified_installments($reply, $reference, $price, $paid, $this->testMode);
    }

    public function retrieveStatus(string $providerReference): ?string
    {
        $res = $this->queryOrder($providerReference);
        if (($res['status'] ?? '') === 'success') {
            return 'HELD';
        }
        return ($res['status'] ?? '') === 'error' && (string)($res['err_no'] ?? '') === '004' ? null : 'ERROR';
    }

    public function refund(string $providerReference, int $kurus, ?string $reference = null): RefundResult
    {
        if ($kurus <= 0) {
            return RefundResult::failure('PAYTR_INVALID_REFUND_AMOUNT');
        }
        if ($reference !== null && !preg_match('/^[A-Za-z0-9]{1,64}$/D', $reference)) {
            throw new InvalidArgumentException('INVALID_REFUND_REFERENCE');
        }
        $amount = paytr_kurus_to_decimal($kurus);
        $res = $this->decode(($this->post)(PAYTR_REFUND_URL, [
            'merchant_id'   => $this->merchantId,
            'merchant_oid'  => $providerReference,
            'return_amount' => $amount,
            ...($reference === null ? [] : ['reference_no' => $reference]),
            'paytr_token'   => paytr_sign($this->merchantId . $providerReference . $amount, $this->merchantSalt, $this->merchantKey),
        ]));
        if (($res['status'] ?? '') !== 'success') {
            return RefundResult::failure('PAYTR_REFUND_FAILED: ' . (string)($res['err_msg'] ?? 'no response'));
        }
        if (($res['merchant_oid'] ?? '') !== $providerReference
            || paytr_decimal_kurus($res['return_amount'] ?? null) !== $kurus
            || ($reference !== null && ($res['reference_no'] ?? null) !== $reference)) {
            return RefundResult::failure('PAYTR_REFUND_UNCONFIRMED');
        }
        return RefundResult::success($reference ?? 'PAYTR-REFUND-' . $providerReference . '-' . $kurus);
    }

    /** PayTR signs the form body itself (no header); $headers is unused. */
    public function verifyWebhookSignature(string $rawBody, array $headers): bool
    {
        parse_str($rawBody, $post);
        return paytr_verify_callback($post, $this->merchantSalt, $this->merchantKey);
    }

    /** @return array<string, mixed> */
    private function decode(?string $body): array
    {
        $data = $body === null ? null : json_decode($body, true);
        return is_array($data) ? $data : [];
    }
}
