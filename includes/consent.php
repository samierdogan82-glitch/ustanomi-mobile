<?php
declare(strict_types=1);

/**
 * 18+ gate and terms/KVKK consent.
 *
 * Signing in by phone (api/verify_otp.php) is also the sign-up, so the client
 * has to confirm the user is an adult and has accepted the current version of
 * the legal texts. The version is a date string shared with the app
 * (flutter_app/lib/features/legal/legal_texts.dart: kLegalVersion); when it
 * changes, me.php answers needsConsent=true and the app asks again.
 *
 * Validators are pure so tests/php/consent_test.php runs them without a DB.
 */

require_once __DIR__ . '/rate-limit.php';

/** Bump together with kLegalVersion in the app whenever a legal text changes. */
const USTANOMI_TERMS_VERSION = '2026-11-29';

/** Documents a sign-in accepts in one go (slugs of /legal/:slug). */
const USTANOMI_CONSENT_DOCS = ['kullanim-kosullari', 'kvkk'];

const USTANOMI_MIN_AGE = 18;

const USTANOMI_CONSENT_MSG_AGE      = '18 yaşından büyük olduğunuzu onaylamanız gerekir.';
const USTANOMI_CONSENT_MSG_VERSION  = 'Kullanım Koşulları güncellendi; lütfen güncel metni kabul edin.';
const USTANOMI_CONSENT_MSG_BIRTH    = 'Doğum tarihi geçersiz (GG.AA.YYYY veya YYYY-AA-GG).';
const USTANOMI_CONSENT_MSG_UNDERAGE = 'Ustanomi 18 yaş ve üzeri kullanıcılar içindir.';

/** True when the client accepted exactly the version we currently publish. */
function consent_version_is_current(?string $version): bool
{
    return is_string($version) && trim($version) === USTANOMI_TERMS_VERSION;
}

/**
 * Parses "YYYY-MM-DD" or "DD.MM.YYYY" into "YYYY-MM-DD"; null when the text
 * is not a real calendar date or lies in the future.
 */
function consent_parse_birth_date(string $raw, ?DateTimeImmutable $today = null): ?string
{
    $today ??= new DateTimeImmutable('today');
    $raw = trim($raw);
    if (preg_match('/^(\d{4})-(\d{1,2})-(\d{1,2})$/', $raw, $m) === 1) {
        [$y, $mo, $d] = [(int)$m[1], (int)$m[2], (int)$m[3]];
    } elseif (preg_match('/^(\d{1,2})[.\/](\d{1,2})[.\/](\d{4})$/', $raw, $m) === 1) {
        [$d, $mo, $y] = [(int)$m[1], (int)$m[2], (int)$m[3]];
    } else {
        return null;
    }
    if (!checkdate($mo, $d, $y) || $y < 1900) {
        return null;
    }
    $date = sprintf('%04d-%02d-%02d', $y, $mo, $d);
    return $date > $today->format('Y-m-d') ? null : $date;
}

/** Completed years between a "YYYY-MM-DD" birth date and today. */
function consent_age_on(string $birthDate, DateTimeImmutable $today): int
{
    $birth = DateTimeImmutable::createFromFormat('!Y-m-d', $birthDate);
    if ($birth === false) {
        return 0;
    }
    return $birth->diff($today)->invert === 1 ? 0 : (int)$birth->diff($today)->y;
}

function consent_is_adult(string $birthDate, ?DateTimeImmutable $today = null): bool
{
    return consent_age_on($birthDate, $today ?? new DateTimeImmutable('today')) >= USTANOMI_MIN_AGE;
}

/**
 * Validates the consent part of a verify_otp payload.
 *
 *   ageConfirmed  bool   required true
 *   termsVersion  string required, must equal USTANOMI_TERMS_VERSION
 *   birthDate     string optional; when present it must parse and be 18+
 *
 * @param array<string,mixed> $payload
 * @return array{errors: array<string,string>, values: array{birthDate: ?string}, underage: bool}
 */
function validate_signup_consent(array $payload, ?DateTimeImmutable $today = null): array
{
    $today ??= new DateTimeImmutable('today');
    $errors = [];
    $underage = false;

    $age = $payload['ageConfirmed'] ?? null;
    if (!($age === true || $age === 1 || $age === '1' || $age === 'true')) {
        $errors['ageConfirmed'] = USTANOMI_CONSENT_MSG_AGE;
    }

    $version = $payload['termsVersion'] ?? null;
    if (!is_string($version) || !consent_version_is_current($version)) {
        $errors['termsVersion'] = USTANOMI_CONSENT_MSG_VERSION;
    }

    $birthDate = null;
    $rawBirth = trim((string)($payload['birthDate'] ?? ''));
    if ($rawBirth !== '') {
        $birthDate = consent_parse_birth_date($rawBirth, $today);
        if ($birthDate === null) {
            $errors['birthDate'] = USTANOMI_CONSENT_MSG_BIRTH;
        } elseif (!consent_is_adult($birthDate, $today)) {
            $errors['birthDate'] = USTANOMI_CONSENT_MSG_UNDERAGE;
            $underage = true;
            $birthDate = null; // never store a minor's birth date
        }
    }

    return ['errors' => $errors, 'values' => ['birthDate' => $birthDate], 'underage' => $underage];
}

/** True when the users row has not accepted the current terms version. */
function user_needs_consent(array $row): bool
{
    return !consent_version_is_current(isset($row['terms_version']) ? (string)$row['terms_version'] : null);
}

/** Error envelope for a failed consent validation (HTTP 400). */
function consent_error_payload(array $errors, array $extra = []): array
{
    return array_merge([
        'status'    => 'error',
        'success'   => false,
        'errorCode' => 'CONSENT_REQUIRED',
        'error'     => 'CONSENT_REQUIRED',
        'message'   => (string)(reset($errors) ?: USTANOMI_CONSENT_MSG_AGE),
        'errors'    => $errors,
    ], $extra);
}

/**
 * Records an acceptance: latest state on users, one user_consents row per
 * document. $birthDate is only written when given (never cleared).
 */
function record_user_consent(PDO $pdo, int $userId, string $ip, ?string $birthDate = null): void
{
    $sets = 'age_confirmed_at = NOW(), terms_version = :v, terms_accepted_at = NOW()';
    $params = [':v' => USTANOMI_TERMS_VERSION, ':id' => $userId];
    if ($birthDate !== null) {
        $sets .= ', birth_date = :bd';
        $params[':bd'] = $birthDate;
    }
    $pdo->prepare("UPDATE users SET $sets WHERE id = :id")->execute($params);

    $ins = $pdo->prepare(
        'INSERT INTO user_consents (user_id, doc_slug, version, accepted_at, ip)
         VALUES (:uid, :slug, :v, NOW(), :ip)'
    );
    foreach (USTANOMI_CONSENT_DOCS as $slug) {
        $ins->execute([':uid' => $userId, ':slug' => $slug, ':v' => USTANOMI_TERMS_VERSION, ':ip' => mb_substr($ip, 0, 45)]);
    }
}

/** Client IP for the consent row (same proxy rule as the rate limiter). */
function consent_client_ip(array $server): string
{
    $ip = rate_limit_client_ip($server);
    return $ip === '' ? '0.0.0.0' : $ip;
}
