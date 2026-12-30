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
const USTANOMI_DM_HIDDEN = '[ÖDEME DOĞRULANDIĞINDA AÇILIR]';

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

/** Reactions a message can get (one per person per message). */
const USTANOMI_DM_REACTIONS = ['❤️', '😂', '😮', '😢', '👍', '🙏'];

/** Folder (under uploads/) of photos sent in chats; names are random. */
const USTANOMI_DM_MEDIA_DIR = 'dm';

/** Placeholder body of a photo message sent without a caption. */
const USTANOMI_DM_PHOTO_PREVIEW = '📷 Fotoğraf';

/** True for an emoji from USTANOMI_DM_REACTIONS. */
function dm_reaction_ok(mixed $emoji): bool
{
    return is_string($emoji) && in_array($emoji, USTANOMI_DM_REACTIONS, true);
}

/**
 * Reaction rows (message_id, user_id, emoji) -> per message:
 * [{emoji, count, mine}] in USTANOMI_DM_REACTIONS order.
 * @return array<int, list<array{emoji:string,count:int,mine:bool}>>
 */
function dm_reaction_summary(array $rows, int $me): array
{
    $by = [];
    foreach ($rows as $r) {
        $mid = (int)$r['message_id'];
        $e   = (string)$r['emoji'];
        if (!dm_reaction_ok($e)) {
            continue;
        }
        $by[$mid][$e]['count'] = ($by[$mid][$e]['count'] ?? 0) + 1;
        $by[$mid][$e]['mine']  = ($by[$mid][$e]['mine'] ?? false) || (int)$r['user_id'] === $me;
    }
    $out = [];
    foreach ($by as $mid => $emojis) {
        foreach (USTANOMI_DM_REACTIONS as $e) {
            if (isset($emojis[$e])) {
                $out[$mid][] = ['emoji' => $e, 'count' => $emojis[$e]['count'], 'mine' => $emojis[$e]['mine']];
            }
        }
    }
    return $out;
}

/** Stored chat photo name -> access-checked URL (api/media.php; null for anything not ours). */
function dm_media_url(?string $file): ?string
{
    if ($file === null || preg_match('/^[a-f0-9]{32}\.jpg$/', $file) !== 1) {
        return null;
    }
    require_once __DIR__ . '/video-upload.php';
    return uploads_public_base() . '/api/media.php?dm=' . $file;
}

/**
 * Body of a message to send: a photo may come without a caption (then it
 * reads "📷 Fotoğraf" in previews), every other type needs text.
 */
function dm_send_body(string $raw, string $type): string
{
    if ($type === 'PHOTO' && trim($raw) === '') {
        return USTANOMI_DM_PHOTO_PREVIEW;
    }
    return normalize_dm_body($raw);
}

/**
 * Whether a thread is a message request for me (it waits in "İstekler").
 * It is not when I wrote in it, follow the other person, we have any job /
 * lead / offer between us, I accepted it, or I am a pro and they are a
 * customer (a customer's message is a pro's lead, it must not be missed).
 *
 * @param array{iWrote:bool, iFollow:bool, hasDeal:bool, accepted:bool, meIsPro:bool, otherIsPro:bool} $f
 */
function dm_is_request(array $f): bool
{
    if ($f['iWrote'] || $f['iFollow'] || $f['hasDeal'] || $f['accepted']) {
        return false;
    }
    return !($f['meIsPro'] && !$f['otherIsPro']);
}

/** A DECLINED thread stays hidden until a message newer than the decline. */
function dm_declined_hidden(?string $state, int $declinedAtId, int $lastMessageId): bool
{
    return $state === 'DECLINED' && $lastMessageId <= $declinedAtId;
}

/**
 * The facts dm_is_request() needs, for me and each of $others, in a handful
 * of queries. $proIds: which user ids (me included) are pros.
 *
 * @param array<int,string> $threadOf other user id => thread code
 * @return array<int, array{iWrote:bool, iFollow:bool, hasDeal:bool, accepted:bool}>
 */
function dm_request_facts(PDO $pdo, int $me, array $threadOf): array
{
    $others = array_keys($threadOf);
    $out    = [];
    foreach ($others as $o) {
        $out[$o] = ['iWrote' => false, 'iFollow' => false, 'hasDeal' => false, 'accepted' => false];
    }
    if ($others === []) {
        return $out;
    }
    $inO = implode(',', array_fill(0, count($others), '?'));
    $codes = array_values($threadOf);
    $inT = implode(',', array_fill(0, count($codes), '?'));

    $q = $pdo->prepare("SELECT DISTINCT recipient_user_id FROM dm_messages WHERE sender_user_id = ? AND recipient_user_id IN ($inO)");
    $q->execute([$me, ...$others]);
    foreach ($q->fetchAll(PDO::FETCH_COLUMN) as $o) {
        $out[(int)$o]['iWrote'] = true;
    }
    $q = $pdo->prepare("SELECT target_user_id FROM pro_follows WHERE follower_user_id = ? AND target_user_id IN ($inO)");
    $q->execute([$me, ...$others]);
    foreach ($q->fetchAll(PDO::FETCH_COLUMN) as $o) {
        $out[(int)$o]['iFollow'] = true;
    }
    $q = $pdo->prepare("SELECT thread_code FROM dm_thread_states WHERE user_id = ? AND state = 'ACCEPTED' AND thread_code IN ($inT)");
    $q->execute([$me, ...$codes]);
    $acceptedCodes = array_flip($q->fetchAll(PDO::FETCH_COLUMN));
    foreach ($threadOf as $o => $code) {
        $out[$o]['accepted'] = isset($acceptedCodes[$code]);
    }
    // Any job, lead or offer between us, in either direction.
    $deal = $pdo->prepare(
        "SELECT CASE WHEN customer_id = ? THEN master_id ELSE customer_id END FROM service_requests
          WHERE (customer_id = ? AND master_id IN ($inO)) OR (master_id = ? AND customer_id IN ($inO))
         UNION
         SELECT CASE WHEN l.owner_customer_id = ? THEN o.pro_user_id ELSE l.owner_customer_id END
           FROM pro_offers o JOIN leads l ON l.id = o.lead_id
          WHERE (l.owner_customer_id = ? AND o.pro_user_id IN ($inO)) OR (o.pro_user_id = ? AND l.owner_customer_id IN ($inO))
         UNION
         SELECT CASE WHEN owner_customer_id = ? THEN COALESCE(target_pro_user_id, assigned_pro_user_id) ELSE owner_customer_id END
           FROM leads
          WHERE (owner_customer_id = ? AND (target_pro_user_id IN ($inO) OR assigned_pro_user_id IN ($inO)))
             OR ((target_pro_user_id = ? OR assigned_pro_user_id = ?) AND owner_customer_id IN ($inO))"
    );
    $deal->execute([
        $me, $me, ...$others, ...[$me], ...$others,
        $me, $me, ...$others, ...[$me], ...$others,
        $me, $me, ...$others, ...$others, ...[$me, $me], ...$others,
    ]);
    foreach ($deal->fetchAll(PDO::FETCH_COLUMN) as $o) {
        if ($o !== null && isset($out[(int)$o])) {
            $out[(int)$o]['hasDeal'] = true;
        }
    }
    return $out;
}

/**
 * Inbox badge: unread messages in the main box. Message requests are
 * counted on their own and muted threads ("Sessize al") do not count.
 *
 * @param list<array{isRequest: bool, muted: bool, unread: int}> $threads
 */
function dm_badge_unread(array $threads): int
{
    $n = 0;
    foreach ($threads as $t) {
        if (empty($t['isRequest']) && empty($t['muted'])) {
            $n += (int)($t['unread'] ?? 0);
        }
    }
    return $n;
}

/** Thread codes (of the given ones) this user muted, as a set. */
function dm_muted_threads(PDO $pdo, int $userId, array $threadCodes): array
{
    $codes = array_values(array_unique(array_map('strval', $threadCodes)));
    if ($codes === []) {
        return [];
    }
    $in = implode(',', array_fill(0, count($codes), '?'));
    $q = $pdo->prepare("SELECT thread_code FROM dm_thread_mutes WHERE user_id = ? AND thread_code IN ($in)");
    $q->execute([$userId, ...$codes]);
    return array_fill_keys($q->fetchAll(PDO::FETCH_COLUMN), true);
}

function dm_set_muted(PDO $pdo, int $userId, string $threadCode, bool $muted): void
{
    if ($muted) {
        $pdo->prepare('INSERT IGNORE INTO dm_thread_mutes (user_id, thread_code) VALUES (:u, :t)')
            ->execute([':u' => $userId, ':t' => $threadCode]);
    } else {
        $pdo->prepare('DELETE FROM dm_thread_mutes WHERE user_id = :u AND thread_code = :t')
            ->execute([':u' => $userId, ':t' => $threadCode]);
    }
}
