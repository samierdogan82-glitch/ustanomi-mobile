<?php
declare(strict_types=1);

require_once __DIR__ . '/sms_sender.php';
require_once __DIR__ . '/http.php';

/**
 * Netgsm single-SMS REST API skeleton (https://api.netgsm.com.tr/sms/send/get).
 * Credentials and the sender header (msgheader) come only from the
 * environment (see docs/DEPLOY_CYBERPANEL.md); account approval and the
 * sender ID itself are provisioned outside this codebase. Response parsing
 * below is a first pass (Netgsm returns "<jobId> <refId>" on success, a
 * short numeric error code otherwise) and should be checked against a real
 * account before going live.
 */
final class NetgsmSender implements SmsSender
{
    private const ENDPOINT = 'https://api.netgsm.com.tr/sms/send/get';

    public function __construct(
        private readonly string $usercode,
        private readonly string $password,
        private readonly string $senderId,
    ) {
    }

    public static function fromEnv(): self
    {
        $usercode = trim((string)(getenv('NETGSM_USERCODE') ?: ''));
        $password = trim((string)(getenv('NETGSM_PASSWORD') ?: ''));
        $senderId = trim((string)(getenv('NETGSM_SENDER_ID') ?: ''));
        if ($usercode === '' || $password === '' || $senderId === '') {
            throw new RuntimeException(
                'NETGSM_USERCODE/NETGSM_PASSWORD/NETGSM_SENDER_ID tanımlı değil: ustanomi.env dosyasına ekleyin.'
            );
        }
        return new self($usercode, $password, $senderId);
    }

    /** Query params for self::ENDPOINT; pure, no network call. */
    public function buildRequest(string $phone, string $message): array
    {
        return [
            'usercode'  => $this->usercode,
            'password'  => $this->password,
            'gsmno'     => ltrim($phone, '+'),
            'message'   => $message,
            'msgheader' => $this->senderId,
        ];
    }

    public function send(string $phone, string $message): SmsSendResult
    {
        $raw = sms_http_get(self::ENDPOINT, $this->buildRequest($phone, $message));
        if ($raw === null) {
            return SmsSendResult::failure('NETGSM_HTTP_ERROR');
        }
        $code = trim(explode(' ', $raw)[0] ?? '');
        // A job id is long; Netgsm's short error codes (e.g. "20", "30", "70") are not.
        if ($code === '' || !ctype_digit($code) || strlen($code) < 3) {
            return SmsSendResult::failure('NETGSM_ERROR_' . ($code !== '' ? $code : 'UNKNOWN'));
        }
        return SmsSendResult::success($code);
    }
}
