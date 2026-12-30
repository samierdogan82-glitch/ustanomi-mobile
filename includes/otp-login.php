<?php
declare(strict_types=1);

/**
 * Phone (OTP) sign-in helpers. The users table requires a unique e-mail and a
 * password hash; phone-only accounts get a placeholder e-mail that can never
 * receive mail and a random hash that can never be used to log in.
 */

const USTANOMI_PHONE_EMAIL_DOMAIN = 'phone.ustanomi.invalid';

/** Validate the input before stripping presentation separators or using
 * the review allow-list, phone counter, session key or SMS provider. */
function otp_mobile_e164(mixed $input): ?string
{
    if (!is_string($input) || strlen($input) > 40) {
        return null;
    }
    $compact = str_replace([' ', '-', '(', ')', '.'], '', $input);
    if (!preg_match('/\A(?:\+?90|0)?(5[0-9]{9})\z/', $compact, $matches)) {
        return null;
    }
    return '+90' . $matches[1];
}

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

/*
 * Store-review bypass. App Store / Play reviewers cannot receive an SMS, so a
 * short allow-list of phones (USTANOMI_REVIEW_PHONES, comma-separated E.164)
 * signs in with one fixed code (USTANOMI_REVIEW_OTP, 6 digits). Both come from
 * the environment only; the code is never logged and never echoed back.
 */

/** Allow-listed review phones as digit strings (see phone_digits()). */
function review_phones(?string $env = null): array
{
    $env ??= (string)(getenv('USTANOMI_REVIEW_PHONES') ?: '');
    $out = [];
    foreach (explode(',', $env) as $raw) {
        $d = phone_digits($raw);
        if (strlen($d) >= 10 && strlen($d) <= 15) {
            $out[] = $d;
        }
    }
    return array_values(array_unique($out));
}

/** True only for an allow-listed phone; an empty allow-list matches nobody. */
function is_review_phone(string $phone, ?string $env = null): bool
{
    $d = phone_digits($phone);
    return $d !== '' && in_array($d, review_phones($env), true);
}

/** The fixed review code, or null when unset or not exactly 6 digits. */
function review_otp_code(?string $env = null): ?string
{
    $code = trim((string)($env ?? (getenv('USTANOMI_REVIEW_OTP') ?: '')));
    return preg_match('/^\d{6}$/', $code) === 1 ? $code : null;
}

/**
 * The code send_otp.php must store for this phone instead of a random one, or
 * null for a normal user. Non-null also means "do not send an SMS".
 */
function review_otp_for(string $phone, ?string $phonesEnv = null, ?string $otpEnv = null): ?string
{
    if (!is_review_phone($phone, $phonesEnv)) {
        return null;
    }
    return review_otp_code($otpEnv);
}

/**
 * verify_otp.php: whether a code typed for a pending *review* OTP is accepted.
 * The phone must still be allow-listed at verify time and the code must equal
 * the configured one; any other phone with that code is refused.
 */
function review_login_allowed(string $phone, string $otp, ?string $phonesEnv = null, ?string $otpEnv = null): bool
{
    $expected = review_otp_for($phone, $phonesEnv, $otpEnv);
    return $expected !== null && hash_equals($expected, trim($otp));
}
