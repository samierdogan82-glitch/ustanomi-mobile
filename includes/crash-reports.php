<?php

declare(strict_types=1);

/**
 * App crash / uncaught error reports (api/client_log.php, crash_reports
 * table). Pure validation, scrubbing and fingerprinting, tested without a
 * DB in tests/php/crash_reports_test.php. Dependency-free baseline from
 * docs/ROADMAP.md (Altyapı: çökme raporlama); Sentry can be added later on
 * the same app-side hooks.
 */

const CRASH_KINDS = ['flutter', 'async', 'platform', 'zone'];
const CRASH_PLATFORMS = ['android', 'ios', 'web', 'other'];
const CRASH_MESSAGE_MAX = 500;
const CRASH_STACK_MAX = 3000;
const CRASH_BODY_MAX = 4096;

/**
 * Removes personal data an exception message may carry: e-mails, phone
 * numbers / long digit runs (TCKN, IBAN digits, card numbers), IBANs,
 * bearer tokens / long hex or base64 secrets, and query strings of URLs.
 */
function crash_scrub(string $text): string
{
    $text = (string)preg_replace('/[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}/i', '<email>', $text);
    $text = (string)preg_replace('/\bTR\d{2}[0-9 ]{20,30}\b/i', '<iban>', $text);
    $text = (string)preg_replace('/(https?:\/\/[^\s?#]+)[?#][^\s]*/i', '$1?<q>', $text);
    $text = (string)preg_replace('/\b(Bearer|token|cookie|password|sifre|şifre)\b\s*[:=]?\s*\S+/iu', '$1 <secret>', $text);
    $text = (string)preg_replace('/\b[A-Za-z0-9+\/_\-]{32,}={0,2}/', '<secret>', $text);
    $text = (string)preg_replace('/\+?\d[\d \-()]{8,}\d/', '<number>', $text);
    return (string)preg_replace('/(?<![0-9])[0-9]{6}(?![0-9])/', '<code>', $text);
}

/** Collapses volatile parts (numbers, hex ids, quoted values) so repeats group together. */
function crash_normalize(string $text): string
{
    $text = (string)preg_replace('/0x[0-9a-f]+/i', '0x?', $text);
    $text = (string)preg_replace('/\d+/', '#', $text);
    $text = (string)preg_replace('/(["\'])(?:(?!\1).){1,80}\1/u', '$1?$1', $text);
    return trim((string)preg_replace('/\s+/', ' ', $text));
}

/** sha256 over kind, normalized message and the first 5 normalized stack lines. */
function crash_fingerprint(string $kind, string $message, string $stack): string
{
    $lines = array_slice(array_values(array_filter(array_map('trim', explode("\n", $stack)), static fn(string $l): bool => $l !== '')), 0, 5);
    return hash('sha256', $kind . "\n" . crash_normalize($message) . "\n" . implode("\n", array_map('crash_normalize', $lines)));
}

/**
 * Validates and cleans a client report.
 *
 * @return array{ok: bool, error?: string, row?: array{fingerprint: string, kind: string, message: string, stack: string, app_version: string, platform: string, os_version: string}}
 */
function crash_report_row(array $in): array
{
    $kind = (string)($in['kind'] ?? '');
    if (!in_array($kind, CRASH_KINDS, true)) {
        return ['ok' => false, 'error' => 'INVALID_KIND'];
    }
    $message = trim(crash_scrub((string)($in['message'] ?? '')));
    if ($message === '') {
        return ['ok' => false, 'error' => 'MESSAGE_REQUIRED'];
    }
    $version = (string)($in['appVersion'] ?? '');
    if (!preg_match('/^[0-9A-Za-z.+\-]{1,40}$/', $version)) {
        return ['ok' => false, 'error' => 'INVALID_VERSION'];
    }
    $platform = strtolower((string)($in['platform'] ?? ''));
    if (!in_array($platform, CRASH_PLATFORMS, true)) {
        $platform = 'other';
    }
    $os = mb_substr((string)preg_replace('/[^\p{L}\p{N} ._\-()\/]/u', '', (string)($in['osVersion'] ?? '')), 0, 60);
    $stack = mb_substr(crash_scrub((string)($in['stack'] ?? '')), 0, CRASH_STACK_MAX);
    $message = mb_substr($message, 0, CRASH_MESSAGE_MAX);
    return ['ok' => true, 'row' => [
        'fingerprint' => crash_fingerprint($kind, $message, $stack),
        'kind'        => $kind,
        'message'     => $message,
        'stack'       => $stack,
        'app_version' => $version,
        'platform'    => $platform,
        'os_version'  => $os,
    ]];
}

/** Insert or bump the (fingerprint, app_version) row. */
function crash_report_save(PDO $pdo, array $row, ?int $userId): void
{
    $pdo->prepare(
        'INSERT INTO crash_reports (fingerprint, kind, message, stack, app_version, platform, os_version, last_user_id)
         VALUES (:fp, :kind, :msg, :stack, :ver, :plat, :os, :uid)
         ON DUPLICATE KEY UPDATE occurrences = occurrences + 1, last_seen_at = CURRENT_TIMESTAMP,
                                 last_user_id = COALESCE(VALUES(last_user_id), last_user_id), os_version = VALUES(os_version)'
    )->execute([
        ':fp' => $row['fingerprint'], ':kind' => $row['kind'], ':msg' => $row['message'], ':stack' => $row['stack'],
        ':ver' => $row['app_version'], ':plat' => $row['platform'], ':os' => $row['os_version'], ':uid' => $userId,
    ]);
}
