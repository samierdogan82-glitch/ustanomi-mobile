<?php
declare(strict_types=1);

require_once __DIR__ . '/payment_gateway.php';
require_once __DIR__ . '/../pdo-security-bootstrap.php'; // verify_webhook_hmac()

/**
 * Never touches the network and never moves real money. Default gateway
 * when USTANOMI_PAYMENT_PROVIDER is unset, so no deployment can charge a
 * real card by accident; also used directly by tests. Every checkout is
 * approved immediately (no 3DS redirect) and every refund succeeds.
 *
 * Webhook signatures are verified with the same HMAC-SHA256 scheme
 * api/payment_webhook.php already used directly (ESCROW_WEBHOOK_SECRET env,
 * X-Webhook-Signature header) — a real provider's gateway class will
 * implement its own format (iyzico HMACSHA256 / PayTR hash) instead.
 */
final class FakeGateway implements PaymentGateway
{
    /** @var list<array{transactionId: string, amountKurus: int}> */
    private static array $checkouts = [];

    /** @var list<array{providerReference: string, kurus: int}> */
    private static array $refunds = [];

    public function initializeCheckout(string $transactionId, int $amountKurus, ?CheckoutBuyer $buyer = null): CheckoutIntent
    {
        self::$checkouts[] = ['transactionId' => $transactionId, 'amountKurus' => $amountKurus];
        return CheckoutIntent::immediate('FAKE-PAY-' . $transactionId);
    }

    public function retrieveStatus(string $providerReference): ?string
    {
        return str_starts_with($providerReference, 'FAKE-PAY-') ? 'HELD' : null;
    }

    public function refund(string $providerReference, int $kurus): RefundResult
    {
        self::$refunds[] = ['providerReference' => $providerReference, 'kurus' => $kurus];
        return RefundResult::success('FAKE-REFUND-' . count(self::$refunds));
    }

    /** Matches PaytrGateway::refundStatus() for tests; returns $reference only when recorded in $refunds or fixture. */
    public function refundStatus(string $oid, int $kurus, string $reference, int $collected, bool $legacy): ?string
    {
        foreach (self::$refunds as $r) {
            if ($r['providerReference'] === $oid && $r['kurus'] === $kurus && $reference !== '') {
                return $reference;
            }
        }
        return null;
    }

    public function verifyWebhookSignature(string $rawBody, array $headers): bool
    {
        $signature = trim((string)($headers['HTTP_X_WEBHOOK_SIGNATURE'] ?? ''));
        $secretKey = (string)(getenv('ESCROW_WEBHOOK_SECRET') ?: '');
        return verify_webhook_hmac($rawBody, $secretKey, $signature);
    }

    /** @return list<array{transactionId: string, amountKurus: int}> */
    public static function checkouts(): array
    {
        return self::$checkouts;
    }

    /** @return list<array{providerReference: string, kurus: int}> */
    public static function refunds(): array
    {
        return self::$refunds;
    }

    public static function reset(): void
    {
        self::$checkouts = [];
        self::$refunds = [];
    }
}
