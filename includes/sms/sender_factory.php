<?php
declare(strict_types=1);

require_once __DIR__ . '/../runtime-environment.php';
require_once __DIR__ . '/sms_sender.php';
require_once __DIR__ . '/fake_sender.php';
require_once __DIR__ . '/netgsm_sender.php';
require_once __DIR__ . '/iletimerkezi_sender.php';

/** USTANOMI_SMS_PROVIDER values this factory understands. */
const SMS_PROVIDERS = ['fake', 'netgsm', 'iletimerkezi'];

/**
 * Picks the SmsSender for USTANOMI_SMS_PROVIDER (or the given override),
 * defaulting to FakeSender so an unconfigured or misconfigured deployment
 * never sends a real SMS by accident.
 */
function sms_sender_from_env(?string $provider = null): SmsSender
{
    if (local_environment()) {
        return new FakeSender();
    }
    $provider = strtolower(trim($provider ?? (string)(getenv('USTANOMI_SMS_PROVIDER') ?: 'fake')));
    return match ($provider) {
        'netgsm'       => NetgsmSender::fromEnv(),
        'iletimerkezi' => IletiMerkeziSender::fromEnv(),
        default        => new FakeSender(),
    };
}
