<?php
declare(strict_types=1);

require_once __DIR__ . '/sms_sender.php';
require_once __DIR__ . '/http.php';

/**
 * İleti Merkezi send-sms JSON API skeleton
 * (https://api.iletimerkezi.com/v1/send-sms/get/json). Credentials and the
 * sender come only from the environment (see docs/DEPLOY_CYBERPANEL.md);
 * account approval and the sender ID are provisioned outside this codebase.
 * `iys` is always "0": İYS consent applies only to marketing SMS, never to
 * this OTP flow (see docs/ROADMAP.md "SMS ile pazarlama/hatırlatma").
 * Response parsing below is a first pass and should be checked against a
 * real account before going live.
 */
final class IletiMerkeziSender implements SmsSender
{
    private const ENDPOINT = 'https://api.iletimerkezi.com/v1/send-sms/get/json';

    public function __construct(
        private readonly string $apiKey,
        private readonly string $apiHash,
        private readonly string $senderId,
    ) {
    }

    public static function fromEnv(): self
    {
        $apiKey   = trim((string)(getenv('ILETIMERKEZI_API_KEY') ?: ''));
        $apiHash  = trim((string)(getenv('ILETIMERKEZI_API_HASH') ?: ''));
        $senderId = trim((string)(getenv('ILETIMERKEZI_SENDER_ID') ?: ''));
        if ($apiKey === '' || $apiHash === '' || $senderId === '') {
            throw new RuntimeException(
                'ILETIMERKEZI_API_KEY/ILETIMERKEZI_API_HASH/ILETIMERKEZI_SENDER_ID tanımlı değil: ustanomi.env dosyasına ekleyin.'
            );
        }
        return new self($apiKey, $apiHash, $senderId);
    }

    /** JSON-ready request body for self::ENDPOINT; pure, no network call. */
    public function buildRequest(string $phone, string $message): array
    {
        return [
            'request' => [
                'authentication' => [
                    'key'  => $this->apiKey,
                    'hash' => $this->apiHash,
                ],
                'order' => [
                    'sender'  => $this->senderId,
                    'iys'     => '0',
                    'iysList' => 'BIREYSEL',
                    'message' => [
                        'text'        => $message,
                        'receipients' => ['number' => [ltrim($phone, '+')]],
                    ],
                ],
            ],
        ];
    }

    public function send(string $phone, string $message): SmsSendResult
    {
        $body = json_encode($this->buildRequest($phone, $message), JSON_UNESCAPED_UNICODE);
        if ($body === false) {
            return SmsSendResult::failure('ILETIMERKEZI_ENCODE_ERROR');
        }
        $raw = sms_http_post(self::ENDPOINT, $body);
        if ($raw === null) {
            return SmsSendResult::failure('ILETIMERKEZI_HTTP_ERROR');
        }
        $decoded = json_decode($raw, true);
        $status  = is_array($decoded) ? ($decoded['response']['status']['code'] ?? null) : null;
        if ($status !== '200') {
            return SmsSendResult::failure('ILETIMERKEZI_ERROR_' . (is_string($status) ? $status : 'UNKNOWN'));
        }
        $orderId = $decoded['response']['order']['id'] ?? null;
        return SmsSendResult::success(is_string($orderId) ? $orderId : null);
    }
}
