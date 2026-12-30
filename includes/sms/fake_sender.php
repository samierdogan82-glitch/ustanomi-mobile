<?php
declare(strict_types=1);

require_once __DIR__ . '/sms_sender.php';

/**
 * Never touches the network. Default sender when USTANOMI_SMS_PROVIDER is
 * unset, so no deployment sends a real SMS by accident; also used directly
 * by tests/php/sms_sender_test.php. Keeps every send in a static list so a
 * test can assert what would have gone out.
 */
final class FakeSender implements SmsSender
{
    /** @var list<array{phone: string, message: string}> */
    private static array $sent = [];

    public function send(string $phone, string $message): SmsSendResult
    {
        self::$sent[] = ['phone' => $phone, 'message' => $message];
        return SmsSendResult::success('fake-' . count(self::$sent));
    }

    /** @return list<array{phone: string, message: string}> */
    public static function sent(): array
    {
        return self::$sent;
    }

    public static function reset(): void
    {
        self::$sent = [];
    }
}
