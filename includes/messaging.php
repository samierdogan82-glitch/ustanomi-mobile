<?php
declare(strict_types=1);

/**
 * Messaging helpers (api/dm_chat_escrow.php). Pure functions, tested in
 * tests/php/messaging_test.php.
 */

require_once __DIR__ . '/account-deletion.php';

// Tests load this file without the bootstrap; same escaping as there.
if (!function_exists('e')) {
    function e(string|int|float|null $value): string
    {
        return htmlspecialchars((string)$value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    }
}

const USTANOMI_DM_MAX_CHARS = 2000;

/** Masked placeholder shown until money is held in escrow between the two users. */
const USTANOMI_DM_HIDDEN = '[HAVUZ ONAYINDA AÇILIR]';

/**
 * Escrow states in which customer and pro may see each other's contact details.
 * Before payment is held, sharing numbers invites off-platform deals.
 */
const USTANOMI_CONTACT_REVEAL_STATES = ['FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'CUSTOMER_APPROVED_RELEASED', 'DISPUTED'];

/** Thread code is derived from both ids, so a pair always shares one thread. */
function dm_thread_code(int $a, int $b): string
{
    return 'DM-' . min($a, $b) . '-' . max($a, $b);
}

/** @return array{0:int,1:int}|null participants of a valid thread code */
function dm_thread_participants(string $code): ?array
{
    if (preg_match('/^DM-(\d{1,10})-(\d{1,10})$/', $code, $m) !== 1) {
        return null;
    }
    $a = (int)$m[1];
    $b = (int)$m[2];
    return ($a > 0 && $a < $b) ? [$a, $b] : null;
}

/**
 * Hides phone numbers, IBANs and e-mail addresses, including the common
 * tricks of spacing digits out or writing "sıfır beş".
 */
function dm_mask_contact_info(string $body): string
{
    $s = $body;
    // IBAN (TR + 24 digits, with or without spaces).
    $s = preg_replace('/\bTR\s?\d{2}(?:\s?\d){22}\b/iu', USTANOMI_DM_HIDDEN, $s) ?? $s;
    // E-mail.
    $s = preg_replace('/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/iu', USTANOMI_DM_HIDDEN, $s) ?? $s;
    // Turkish mobile: optional +90 / 0, then 5xx and 7 more digits, any separators.
    $s = preg_replace('/(?:\+?\s?9\s?0[\s.\-()]*|0[\s.\-()]*)?5(?:[\s.\-()]*\d){9}/u', USTANOMI_DM_HIDDEN, $s) ?? $s;
    // Any other run of 10+ digits with separators (landlines, card numbers).
    $s = preg_replace('/\d(?:[\s.\-()]*\d){9,}/u', USTANOMI_DM_HIDDEN, $s) ?? $s;
    return $s;
}

/**
 * Trims and validates a message.
 * @throws InvalidArgumentException with a user-facing Turkish message
 */
function normalize_dm_body(string $raw): string
{
    $s = preg_replace('/[\x00-\x09\x0B-\x1F\x7F]/u', '', $raw) ?? '';
    $s = trim($s);
    if ($s === '') {
        throw new InvalidArgumentException('Mesaj boş olamaz.');
    }
    if (mb_strlen($s) > USTANOMI_DM_MAX_CHARS) {
        throw new InvalidArgumentException('Mesaj en fazla ' . USTANOMI_DM_MAX_CHARS . ' karakter olabilir.');
    }
    return $s;
}

/**
 * Display info for one chat participant from a users row (joined with
 * pro_social_profiles.handle). A deleted account (row missing, is_active = 0
 * or deleted_at set) renders as "Silinmiş Kullanıcı" with no handle, so the
 * client draws no profile link and no composer.
 *
 * @return array{userId: int, name: string, handle: ?string, isPro: bool, isVerified: bool, isDeleted: bool}
 */
function dm_person_from_row(?array $row, int $userId): array
{
    $deleted = $row === null
        || (int)($row['is_active'] ?? 1) !== 1
        || ($row['deleted_at'] ?? null) !== null;
    if ($deleted) {
        return [
            'userId'     => $userId,
            'name'       => USTANOMI_DELETED_USER_NAME,
            'handle'     => null,
            'isPro'      => false,
            'isVerified' => false,
            'isDeleted'  => true,
        ];
    }
    $handle = $row['handle'] ?? null;
    return [
        'userId'     => $userId,
        'name'       => e((string)($row['full_name'] ?? 'Kullanıcı')),
        'handle'     => $handle !== null && $handle !== '' ? '@' . e((string)$handle) : null,
        'isPro'      => (string)($row['role'] ?? '') === 'MASTER',
        'isVerified' => (int)($row['is_verified_master'] ?? 0) === 1,
        'isDeleted'  => false,
    ];
}

/** One-line preview for inbox rows and notifications. */
function dm_preview(string $body, int $max = 80): string
{
    $one = preg_replace('/\s+/u', ' ', trim($body)) ?? '';
    return mb_strlen($one) > $max ? mb_substr($one, 0, $max - 1) . '…' : $one;
}
