<?php
declare(strict_types=1);

/**
 * Validation for user content reports (api/report_content.php).
 * Kept free of DB access so it can be unit-tested without MySQL.
 */

/** Types the app can report today; the table also allows LIVE_STREAM. */
const USTANOMI_REPORTABLE_TYPES = ['TALENT_POST', 'PROFILE', 'COMMENT', 'STORY', 'DM_MESSAGE', 'JOB_REVIEW'];

/** Must match moderation_reports.reason_code. */
const USTANOMI_REPORT_REASONS = ['SPAM', 'FRAUD', 'ABUSE', 'OFF_PLATFORM_PAYMENT', 'INAPPROPRIATE', 'OTHER'];

/**
 * @return array{target_type: string, target_id: int, reason_code: string, details: string}
 * @throws InvalidArgumentException with a user-facing Turkish message
 */
function parse_content_report(array $payload): array
{
    foreach (['targetType', 'reasonCode', 'details'] as $field) {
        if (array_key_exists($field, $payload) && !is_string($payload[$field])) {
            throw new InvalidArgumentException('Geçersiz bildirim.');
        }
    }
    if (!is_int($payload['targetId'] ?? null) && !is_string($payload['targetId'] ?? null)) {
        throw new InvalidArgumentException('Geçersiz içerik.');
    }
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

/**
 * Who is reported when a DM is flagged: the sender, and only the recipient
 * may flag it. The sender gets their own id back so the caller's
 * "you cannot report yourself" check fires; strangers get null (treat as
 * not found so thread membership is not leaked).
 *
 * @param array|false|null $message row with sender_user_id / recipient_user_id, or no row
 */
function dm_report_owner_id($message, int $reporterId): ?int
{
    if (!is_array($message)) {
        return null;
    }
    $sender    = (int)($message['sender_user_id'] ?? 0);
    $recipient = (int)($message['recipient_user_id'] ?? 0);
    if ($sender <= 0 || $reporterId <= 0) {
        return null;
    }
    if ($reporterId === $recipient || $reporterId === $sender) {
        return $sender;
    }
    return null;
}

/** The number is a reference, never an authorization token. Keep it lossless on Web. */
function report_number_id(mixed $value): ?int
{
    if (!is_string($value) || !preg_match('/^BG-([1-9][0-9]{0,15})$/D', $value, $matches)) {
        return null;
    }
    $id = (int)$matches[1];
    return $id <= 9007199254740991 ? $id : null;
}

/** Never expose the sanction, personal data, free text or internal notes. */
function report_public_state(string $status): ?string
{
    return match ($status) {
        'OPEN' => 'PENDING',
        'WARNED', 'HIDDEN', 'DELETED' => 'ACTION_TAKEN',
        'DISMISSED' => 'NO_ACTION',
        default => null,
    };
}
