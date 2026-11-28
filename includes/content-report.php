<?php
declare(strict_types=1);

/**
 * Validation for user content reports (api/report_content.php).
 * Kept free of DB access so it can be unit-tested without MySQL.
 */

/** Types the app can report today; the table also allows DM_MESSAGE / LIVE_STREAM. */
const USTANOMI_REPORTABLE_TYPES = ['TALENT_POST', 'PROFILE', 'COMMENT', 'STORY'];

/** Must match moderation_reports.reason_code. */
const USTANOMI_REPORT_REASONS = ['SPAM', 'FRAUD', 'ABUSE', 'OFF_PLATFORM_PAYMENT', 'INAPPROPRIATE', 'OTHER'];

/**
 * @return array{target_type: string, target_id: int, reason_code: string, details: string}
 * @throws InvalidArgumentException with a user-facing Turkish message
 */
function parse_content_report(array $payload): array
{
    $type = strtoupper(trim((string)($payload['targetType'] ?? '')));
    if (!in_array($type, USTANOMI_REPORTABLE_TYPES, true)) {
        throw new InvalidArgumentException('Bu içerik türü şikâyet edilemez.');
    }
    $id = filter_var($payload['targetId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    if ($id === false || $id === null) {
        throw new InvalidArgumentException('Geçersiz içerik.');
    }
    $reason = strtoupper(trim((string)($payload['reasonCode'] ?? 'OTHER')));
    if (!in_array($reason, USTANOMI_REPORT_REASONS, true)) {
        throw new InvalidArgumentException('Geçersiz şikâyet sebebi.');
    }
    $details = trim(preg_replace('/\s+/u', ' ', (string)($payload['details'] ?? '')) ?? '');
    if ($reason === 'OTHER' && mb_strlen($details) < 5) {
        throw new InvalidArgumentException('Lütfen şikâyetinizi kısaca açıklayın.');
    }
    return [
        'target_type' => $type,
        'target_id'   => (int)$id,
        'reason_code' => $reason,
        'details'     => mb_substr($details, 0, 500),
    ];
}
