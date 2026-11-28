<?php
declare(strict_types=1);

/**
 * Phone (OTP) sign-in helpers. The users table requires a unique e-mail and a
 * password hash; phone-only accounts get a placeholder e-mail that can never
 * receive mail and a random hash that can never be used to log in.
 */

const USTANOMI_PHONE_EMAIL_DOMAIN = 'phone.ustanomi.invalid';

/** Digits only, e.g. "+90 532 123 45 67" -> "905321234567". */
function phone_digits(string $phone): string
{
    $d = preg_replace('/\D+/', '', $phone) ?? '';
    if (strlen($d) === 10 && $d[0] === '5') {
        $d = '90' . $d;
    } elseif (strlen($d) === 11 && str_starts_with($d, '05')) {
        $d = '9' . $d;
    }
    return $d;
}

/** Stored form: E.164 with '+'. */
function phone_e164(string $phone): string
{
    return '+' . phone_digits($phone);
}

function phone_placeholder_email(string $phone): string
{
    return phone_digits($phone) . '@' . USTANOMI_PHONE_EMAIL_DOMAIN;
}

/** "Müşteri 4567" until the user sets a name. */
function phone_display_name(string $phone): string
{
    return 'Müşteri ' . substr(phone_digits($phone), -4);
}

/** A hash no password matches (random 32 bytes, never shown to anyone). */
function unusable_password_hash(): string
{
    return password_hash(bin2hex(random_bytes(32)), PASSWORD_DEFAULT);
}
