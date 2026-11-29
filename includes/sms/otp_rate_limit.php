<?php
declare(strict_types=1);

require_once __DIR__ . '/../rate-limit.php';
require_once __DIR__ . '/../otp-login.php';

/**
 * OTP-specific limits on top of the generic IP-keyed enforce_waf_rate_limit()
 * already used in api/send_otp.php and api/verify_otp.php:
 *  - a phone-keyed send counter, so one number cannot be flooded with codes
 *    from many devices/IPs (an IP-keyed limit alone would not catch that);
 *  - a per-pending-code wrong-attempt counter, so a leaked/guessed code
 *    cannot be brute-forced across the IP limiter's whole window.
 */

const OTP_PHONE_SEND_BUCKET = 'send_otp_phone';
const OTP_PHONE_SEND_MAX = 5;
const OTP_PHONE_SEND_WINDOW_SECONDS = 900;

const OTP_VERIFY_MAX_ATTEMPTS = 5;

/**
 * Counts this phone's sends in the current window and returns the new
 * count. Throws PDOException when the table is unavailable, same contract
 * as rate_limit_hit(); the caller falls back like enforce_waf_rate_limit()
 * does.
 */
function otp_phone_send_hit(PDO $pdo, string $phone): int
{
    $subject = phone_digits($phone);
    $hits = rate_limit_hit(
        $pdo,
        OTP_PHONE_SEND_BUCKET,
        $subject,
        rate_limit_window_start(time(), OTP_PHONE_SEND_WINDOW_SECONDS)
    );
    rate_limit_gc($pdo);
    return $hits;
}

/** True once $attemptsAfterThisFailure has reached the lockout threshold. */
function otp_verify_attempts_exceeded(int $attemptsAfterThisFailure): bool
{
    return $attemptsAfterThisFailure >= OTP_VERIFY_MAX_ATTEMPTS;
}
