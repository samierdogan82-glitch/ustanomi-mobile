<?php
declare(strict_types=1);

/**
 * Lead lifecycle helpers (api/leads.php, api/upload_document.php,
 * api/pro_offers.php). Pure functions, tested in tests/php/leads_test.php.
 *
 * A lead is OPEN_FOR_OFFERS for USTANOMI_LEAD_TTL_DAYS after creation; the
 * owner may cancel it while it is still open and no offer has been accepted.
 * There is no cron: expiry is computed on read and written back lazily.
 */

require_once __DIR__ . '/video-upload.php';

const USTANOMI_LEAD_TTL_DAYS        = 14;
const USTANOMI_LEAD_PHOTO_MAX       = 5;
const USTANOMI_LEAD_PHOTO_MAX_BYTES = 8_388_608; // 8 MB
const USTANOMI_LEAD_PHOTO_MIMES     = ['image/jpeg', 'image/png', 'image/webp'];

/** Expiry timestamp (UTC, MySQL format) for a lead created at $createdAt. */
function lead_expires_at(DateTimeImmutable $createdAt): string
{
    return $createdAt->modify('+' . USTANOMI_LEAD_TTL_DAYS . ' days')->format('Y-m-d H:i:s');
}

/**
 * True when an OPEN_FOR_OFFERS lead's expires_at has passed. Leads in any
 * other state (accepted, cancelled, already EXPIRED) are not "expiring".
 *
 * @param array<string,mixed> $row leads row (state, expires_at)
 */
function lead_is_expired(array $row, DateTimeImmutable $nowUtc): bool
{
    if ((string)($row['state'] ?? '') !== 'OPEN_FOR_OFFERS') {
        return false;
    }
    $raw = trim((string)($row['expires_at'] ?? ''));
    if ($raw === '') {
        return false;
    }
    $at = DateTimeImmutable::createFromFormat('Y-m-d H:i:s', $raw, new DateTimeZone('UTC'));
    return $at !== false && $at <= $nowUtc;
}

/** State as the client should see it: EXPIRED once expires_at has passed. */
function lead_effective_state(array $row, DateTimeImmutable $nowUtc): string
{
    return lead_is_expired($row, $nowUtc) ? 'EXPIRED' : (string)($row['state'] ?? '');
}

/**
 * Why $userId may not cancel this lead, or null when they may. Owner only;
 * the lead must still be OPEN_FOR_OFFERS (not expired) with no accepted offer.
 *
 * @param array<string,mixed> $row
 * @return array{errorCode:string,status:int,message:string}|null
 */
function lead_cancel_error(array $row, int $userId, ?DateTimeImmutable $nowUtc = null): ?array
{
    if ($userId <= 0 || (int)($row['owner_customer_id'] ?? 0) !== $userId) {
        return [
            'errorCode' => 'OWNERSHIP_FORBIDDEN',
            'status'    => 403,
            'message'   => 'Yalnızca talebin sahibi iptal edebilir.',
        ];
    }
    if (($row['accepted_offer_id'] ?? null) !== null && (int)$row['accepted_offer_id'] > 0) {
        return [
            'errorCode' => 'LEAD_HAS_ACCEPTED_OFFER',
            'status'    => 409,
            'message'   => 'Kabul edilmiş teklifi olan talep iptal edilemez; iş ekranından itiraz açabilirsiniz.',
        ];
    }
    $state = lead_effective_state($row, $nowUtc ?? new DateTimeImmutable('now', new DateTimeZone('UTC')));
    if ($state !== 'OPEN_FOR_OFFERS') {
        return [
            'errorCode'    => 'LEAD_NOT_OPEN',
            'status'       => 409,
            'message'      => $state === 'CANCELLED'
                ? 'Bu talep zaten iptal edilmiş.'
                : ($state === 'EXPIRED' ? 'Bu talebin süresi dolmuş.' : 'Bu talep artık iptal edilemez.'),
        ];
    }
    return null;
}

/** @param array<string,mixed> $row */
function lead_cancel_allowed(array $row, int $userId, ?DateTimeImmutable $nowUtc = null): bool
{
    return lead_cancel_error($row, $userId, $nowUtc) === null;
}

/**
 * @return array{max:int,mimes:list<string>,maxBytes:int}
 */
function lead_photo_limits(): array
{
    return [
        'max'      => USTANOMI_LEAD_PHOTO_MAX,
        'mimes'    => USTANOMI_LEAD_PHOTO_MIMES,
        'maxBytes' => USTANOMI_LEAD_PHOTO_MAX_BYTES,
    ];
}

/**
 * Why one more photo may not be attached, or null when it may.
 *
 * @return array{errorCode:string,status:int,message:string}|null
 */
function lead_photo_error(int $existingCount, int $sizeBytes, string $mime): ?array
{
    $limits = lead_photo_limits();
    if ($existingCount >= $limits['max']) {
        return [
            'errorCode' => 'LEAD_PHOTO_LIMIT',
            'status'    => 409,
            'message'   => 'Bir talebe en fazla ' . $limits['max'] . ' fotoğraf eklenebilir.',
        ];
    }
    if ($sizeBytes <= 0 || $sizeBytes > $limits['maxBytes']) {
        return [
            'errorCode' => 'LEAD_PHOTO_TOO_LARGE',
            'status'    => 400,
            'message'   => 'Fotoğraf en fazla ' . (int)($limits['maxBytes'] / 1_048_576) . ' MB olabilir.',
        ];
    }
    if (!in_array(strtolower($mime), $limits['mimes'], true)) {
        return [
            'errorCode' => 'LEAD_PHOTO_TYPE',
            'status'    => 400,
            'message'   => 'Yalnızca JPEG, PNG veya WebP fotoğraf eklenebilir.',
        ];
    }
    return null;
}

/** Public URL for a stored lead photo; only names we generate pass. */
function lead_photo_url(?string $storedFilename): ?string
{
    if ($storedFilename === null
        || preg_match('/^[a-f0-9]{32}\.(jpg|png|webp)$/', $storedFilename) !== 1) {
        return null;
    }
    return uploads_public_base() . '/uploads/documents/' . $storedFilename;
}

/**
 * Groups uploaded_documents rows (lead_id, stored_filename) into
 * leadId => list<url>, dropping names that do not look like ours.
 *
 * @param list<array<string,mixed>> $rows
 * @return array<int,list<string>>
 */
function lead_photo_map(array $rows): array
{
    $out = [];
    foreach ($rows as $r) {
        $leadId = (int)($r['lead_id'] ?? 0);
        $url    = lead_photo_url(isset($r['stored_filename']) ? (string)$r['stored_filename'] : null);
        if ($leadId <= 0 || $url === null) {
            continue;
        }
        $out[$leadId][] = $url;
    }
    return $out;
}
