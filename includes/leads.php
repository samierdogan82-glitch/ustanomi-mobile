<?php
declare(strict_types=1);
require_once __DIR__ . '/lead-schedule.php';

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
            'message'   => 'Teklif kabul edildi. Ödenen işi başlamadan iptal etmek veya itiraz açmak için İşlerim ekranını kullanın.',
        ];
    }
    $state = lead_effective_state($row, $nowUtc ?? new DateTimeImmutable('now', new DateTimeZone('UTC')));
    // A draft that was never published can be dropped as well.
    if ($state !== 'OPEN_FOR_OFFERS' && $state !== 'DRAFT') {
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
 * Direct hire ("Teklif al" on a video / pro profile): the optional target of a
 * new lead, read from the create payload. Both ids must be positive integers
 * when present; anything else is an error rather than a silent broadcast.
 *
 * @param array<string,mixed> $payload
 * @return array{proUserId:?int,postId:?int,error:?array{errorCode:string,status:int,message:string}}
 */
function lead_target_payload(array $payload): array
{
    $parse = static function (mixed $raw): int|false|null {
        if ($raw === null || $raw === '') {
            return null;
        }
        if (is_int($raw)) {
            return $raw > 0 ? $raw : false;
        }
        if (is_string($raw) && preg_match('/^[1-9][0-9]{0,17}$/', trim($raw)) === 1) {
            return (int)trim($raw);
        }
        if (is_float($raw) && $raw > 0 && floor($raw) === $raw) {
            return (int)$raw;
        }
        return false;
    };
    $pro  = $parse($payload['targetProUserId'] ?? null);
    $post = $parse($payload['sourceTalentPostId'] ?? null);
    if ($pro === false || $post === false) {
        return ['proUserId' => null, 'postId' => null, 'error' => [
            'errorCode' => 'INVALID_TARGET',
            'status'    => 400,
            'message'   => 'Hedef uzman veya video kimliği geçersiz.',
        ]];
    }
    // A post without a pro is meaningless; drop it rather than store a dangling id.
    return ['proUserId' => $pro, 'postId' => $pro === null ? null : $post, 'error' => null];
}

/**
 * Why $customerId may not address a lead to this pro, or null when they may.
 * $proRow is the users row of the target (null/false when not found): the
 * target must be a MASTER with a verified badge (unverified pros never see
 * the open-leads list), not suspended and not the customer themself; a block
 * in either direction also refuses.
 *
 * @param array<string,mixed>|false|null $proRow
 * @return array{errorCode:string,status:int,message:string}|null
 */
function lead_target_error(array|false|null $proRow, int $customerId, bool $blockedBetween): ?array
{
    if (!$proRow || (int)($proRow['id'] ?? 0) <= 0 || (int)($proRow['is_active'] ?? 1) !== 1
        || ($proRow['deleted_at'] ?? null) !== null) {
        return ['errorCode' => 'TARGET_PRO_NOT_FOUND', 'status' => 404, 'message' => 'Hedef uzman bulunamadı.'];
    }
    if ((int)$proRow['id'] === $customerId) {
        return ['errorCode' => 'TARGET_SELF', 'status' => 400, 'message' => 'Kendinize talep gönderemezsiniz.'];
    }
    if (strtoupper((string)($proRow['role'] ?? '')) !== 'MASTER') {
        return ['errorCode' => 'TARGET_NOT_PRO', 'status' => 400, 'message' => 'Talep yalnızca bir uzmana yönlendirilebilir.'];
    }
    if ((int)($proRow['is_suspended'] ?? 0) === 1) {
        return ['errorCode' => 'TARGET_PRO_SUSPENDED', 'status' => 409, 'message' => 'Bu uzman şu an talep alamıyor.'];
    }
    if ((int)($proRow['is_verified_master'] ?? 0) !== 1) {
        return ['errorCode' => 'TARGET_PRO_NOT_VERIFIED', 'status' => 409, 'message' => 'Bu uzman henüz doğrulanmadı; talep yalnızca doğrulanmış uzmanlara gönderilebilir.'];
    }
    if ($blockedBetween) {
        return ['errorCode' => 'TARGET_BLOCKED', 'status' => 403, 'message' => 'Bu uzmana talep gönderemezsiniz.'];
    }
    return null;
}

/**
 * WHERE fragment for the pro's lead list: open leads that are untargeted or
 * addressed to this pro, plus the leads assigned to them. Two placeholders
 * because native prepares forbid reusing one.
 */
function lead_pro_visibility_sql(string $proParam, string $proParam2): string
{
    foreach ([$proParam, $proParam2] as $p) {
        if (preg_match('/^:[a-z_][a-z0-9_]*$/', $p) !== 1) {
            throw new InvalidArgumentException('bad placeholder');
        }
    }
    if ($proParam === $proParam2) {
        throw new InvalidArgumentException('placeholders must differ');
    }
    return "((state = \"OPEN_FOR_OFFERS\" AND (target_pro_user_id IS NULL OR target_pro_user_id = $proParam))"
        . " OR assigned_pro_user_id = $proParam2)";
}

/**
 * Who may see a lead row in a list: the owner, any verified pro for an untargeted
 * lead, only the target (or the assigned pro) for a targeted one. Pure mirror of
 * lead_pro_visibility_sql() for tests and for single-lead reads.
 *
 * @param array<string,mixed> $row
 */
function lead_visible_to(array $row, int $userId, string $role): bool
{
    if ($userId <= 0) {
        return false;
    }
    if ($role === 'ADMIN' || (int)($row['owner_customer_id'] ?? 0) === $userId) {
        return true;
    }
    if ($role !== 'MASTER') {
        return false;
    }
    if ((int)($row['assigned_pro_user_id'] ?? 0) === $userId) {
        return true;
    }
    if ((string)($row['state'] ?? '') !== 'OPEN_FOR_OFFERS') {
        return false;
    }
    $target = (int)($row['target_pro_user_id'] ?? 0);
    return $target === 0 || $target === $userId;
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

/** Access-checked URL (api/media.php) for a stored lead photo; only names we generate pass. */
function lead_photo_url(?string $storedFilename): ?string
{
    if ($storedFilename === null
        || preg_match('/^[a-f0-9]{32}\.(jpg|png|webp)$/', $storedFilename) !== 1) {
        return null;
    }
    return uploads_public_base() . '/api/media.php?doc=' . $storedFilename;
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

// Shared by api/leads.php and api/pro_offers.php (needs a PDO; the rest of
// this file stays pure).
/**
 * Writes EXPIRED back for open leads whose expires_at has passed (no cron),
 * closes the offers still pending on them and tells those pros once.
 */
function expire_open_leads(PDO $pdo, string $nowSql, ?int $ownerId): void
{
    try {
        $sql = 'UPDATE leads SET state = "EXPIRED", version = version + 1
                WHERE state = "OPEN_FOR_OFFERS" AND expires_at IS NOT NULL AND expires_at <= :now';
        $params = [':now' => $nowSql];
        if ($ownerId !== null) {
            $sql .= ' AND owner_customer_id = :owner_id';
            $params[':owner_id'] = $ownerId;
        }
        $pdo->prepare($sql)->execute($params);
        // Offers left PENDING on an expired lead: close them and notify.
        $stale = $pdo->query('SELECT o.id, o.lead_id, o.pro_user_id, l.service_title
                              FROM pro_offers o JOIN leads l ON l.id = o.lead_id
                              WHERE o.state = "PENDING" AND l.state = "EXPIRED" LIMIT 200')->fetchAll();
        if ($stale !== []) {
            $ids = array_map(static fn(array $r): int => (int)$r['id'], $stale);
            $pdo->prepare('UPDATE pro_offers SET state = "EXPIRED" WHERE id IN (' . implode(',', $ids) . ') AND state = "PENDING"')->execute();
            if (function_exists('notify_marketplace')) {
                foreach ($stale as $r) {
                    notify_marketplace($pdo, [(int)$r['pro_user_id']], 0, 'LEAD_EXPIRED', [
                        'leadId' => (int)$r['lead_id'], 'leadTitle' => (string)$r['service_title'],
                    ]);
                }
            }
        }
    } catch (Throwable $e) {
        error_log('expire_open_leads failed: ' . get_debug_type($e)); // read-side bookkeeping never blocks the list
    }
}
