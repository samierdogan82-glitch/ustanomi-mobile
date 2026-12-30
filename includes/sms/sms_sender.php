<?php
declare(strict_types=1);

/**
 * Outbound SMS abstraction for OTP dispatch (api/send_otp.php). Callers
 * always go through sms_sender_from_env() (sender_factory.php) and the
 * SmsSender type, never a concrete class directly, so the provider can be
 * swapped with one env var.
 */

interface SmsSender
{
    /**
     * $phone is E.164 ("+905321234567"). Never throws for a provider-side
     * failure (that is SmsSendResult::failure()); only a missing/invalid
     * credential at construction time (see *::fromEnv()) throws.
     */
    public function send(string $phone, string $message): SmsSendResult;
}

final class SmsSendResult
{
    public function __construct(
        public readonly bool $ok,
        public readonly ?string $providerMessageId = null,
        public readonly ?string $error = null,
    ) {
    }

    public static function success(?string $providerMessageId = null): self
    {
        return new self(true, $providerMessageId);
    }

    public static function failure(string $error): self
    {
        return new self(false, null, $error);
    }
}
