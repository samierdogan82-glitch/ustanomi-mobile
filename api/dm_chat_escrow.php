<?php
declare(strict_types=1);

/**
 * Direct messages between customers and pros.
 *
 * GET  ?action=inbox                      -> threads with last message and unread counts
 * GET  ?threadCode=DM-1-2[&afterId=N]     -> messages (participants only), oldest first
 * POST {recipientUserId, messageBody[, messageType, proformaTotalTl]}  -> send
 * POST {action: "read", threadCode, lastMessageId}                    -> mark read
 * POST {action: "react", messageId, emoji|null}                       -> set / clear my reaction
 * POST {action: "request", threadCode, decision: accept|decline}     -> message request answer
 * POST {action: "mute", threadCode, muted: bool}                      -> "Sessize al": no notification, no badge
 * Send also takes replyToMessageId, and messageType PHOTO + mediaToken (from
 * api/dm_media_upload.php).
 *
 * Contact details (phone, IBAN, e-mail) are masked until money for a job
 * between the two users is held in escrow. That is decided here from
 * service_requests, never from the client.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/messaging.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/social.php';

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$uid    = (int)$user['id'];
$pdo    = db();

/** True when a job between the two users has money held in escrow. */
function dm_contact_revealed(PDO $pdo, int $a, int $b): bool
{
    $in = implode(',', array_fill(0, count(USTANOMI_CONTACT_REVEAL_STATES), '?'));
    $q = $pdo->prepare(
        "SELECT 1 FROM service_requests
         WHERE ((customer_id = ? AND master_id = ?) OR (customer_id = ? AND master_id = ?))
           AND escrow_status IN ($in) LIMIT 1"
    );
    $q->execute([$a, $b, $b, $a, ...USTANOMI_CONTACT_REVEAL_STATES]);
    return (bool)$q->fetchColumn();
}

/**
 * Display info for a set of users (name + public handle when they have one).
 * A deleted account, or an id with no row at all, comes back as
 * "Silinmiş Kullanıcı" (includes/messaging.php dm_person_from_row).
 */
function dm_people(PDO $pdo, array $ids): array
{
    $ids = array_values(array_unique(array_map('intval', $ids)));
    if ($ids === []) {
        return [];
    }
    $in = implode(',', array_fill(0, count($ids), '?'));
    $q = $pdo->prepare(
        "SELECT u.id, u.full_name, u.role, u.is_verified_master, u.is_active, u.deleted_at, COALESCE(sp.handle, u.handle) AS handle
         FROM users u LEFT JOIN pro_social_profiles sp ON sp.user_id = u.id WHERE u.id IN ($in)"
    );
    $q->execute($ids);
    $rows = [];
    foreach ($q->fetchAll() as $r) {
        $rows[(int)$r['id']] = $r;
    }
    $out = [];
    foreach ($ids as $id) {
        $out[$id] = dm_person_from_row($rows[$id] ?? null, $id);
    }
    return $out;
}

/**
 * Messages of one thread with their reply quotes and reactions ($rows from
 * DM_MESSAGE_SELECT). One extra query for all reactions.
 */
/**
 * isRequest per other user id (includes/messaging.php dm_is_request).
 * @param array<int,string> $threadOf other user id => thread code
 * @param array<int,array> $people dm_people() rows
 * @return array<int,bool>
 */
function dm_requests_for(PDO $pdo, array $user, array $threadOf, array $people): array
{
    $facts = dm_request_facts($pdo, (int)$user['id'], $threadOf);
    $out   = [];
    foreach ($facts as $other => $f) {
        $out[$other] = dm_is_request($f + [
            'meIsPro'    => ($user['role'] ?? '') === 'MASTER',
            'otherIsPro' => (bool)($people[$other]['isPro'] ?? false),
        ]);
    }
    return $out;
}

function dm_message_rows(PDO $pdo, array $rows, int $me): array
{
    $ids = array_map(static fn(array $r): int => (int)$r['id'], $rows);
    $reactions = [];
    if ($ids !== []) {
        $in = implode(',', array_fill(0, count($ids), '?'));
        $q  = $pdo->prepare("SELECT message_id, user_id, emoji FROM dm_message_reactions WHERE message_id IN ($in)");
        $q->execute($ids);
        $reactions = dm_reaction_summary($q->fetchAll(), $me);
    }
    return array_map(static fn(array $r): array => dm_message_row($r, $me, $reactions[(int)$r['id']] ?? []), $rows);
}

/** Message columns plus the quoted message (reply_*) it answers. */
const DM_MESSAGE_SELECT = 'SELECT m.*, rm.message_body AS reply_body, rm.sender_user_id AS reply_sender,
        rm.moderation_state AS reply_state
    FROM dm_messages m LEFT JOIN dm_messages rm ON rm.id = m.reply_to_message_id';

function dm_message_row(array $r, int $me, array $reactions = []): array
{
    $replyId = ($r['reply_to_message_id'] ?? null) !== null ? (int)$r['reply_to_message_id'] : null;
    return [
        // Quote of the answered message; a removed one reads as such.
        'replyTo'         => $replyId === null ? null : [
            'id'           => $replyId,
            'senderUserId' => (int)($r['reply_sender'] ?? 0),
            'preview'      => ($r['reply_state'] ?? 'VISIBLE') === 'VISIBLE' && isset($r['reply_body'])
                ? e(dm_preview((string)$r['reply_body'], 60)) : 'Mesaj kaldırıldı',
        ],
        'mediaUrl'        => dm_media_url(isset($r['media_filename']) ? (string)$r['media_filename'] : null),
        'reactions'       => $reactions,
        'id'              => (int)$r['id'],
        'threadCode'      => e((string)$r['thread_code']),
        'senderUserId'    => (int)$r['sender_user_id'],
        'recipientUserId' => (int)$r['recipient_user_id'],
        'messageType'     => e((string)$r['message_type']),
        'messageBody'     => e((string)$r['message_body']),
        'proformaTotalTl' => round(((int)$r['proforma_total_kurus']) / 100, 2),
        'proNetShareTl'   => round(((int)$r['pro_net_share_kurus']) / 100, 2),
        'isEscrowLocked'  => (int)$r['is_escrow_locked'] === 1,
        'mine'            => (int)$r['sender_user_id'] === $me,
        'createdAt'       => e((string)$r['created_at']),
    ];
}

if ($method === 'GET') {
    $action = (string)($_GET['action'] ?? '');

    if ($action === 'inbox') {
        // One participant is me and self blocks do not exist, so filtering both
        // columns hides exactly the threads with a blocked / blocking other party.
        $last = $pdo->prepare(
            'SELECT m.* FROM dm_messages m
             JOIN (SELECT thread_code, MAX(id) AS last_id FROM dm_messages
                   WHERE (sender_user_id = :u OR recipient_user_id = :u2) AND moderation_state = "VISIBLE"
                   GROUP BY thread_code) t ON t.last_id = m.id
             WHERE ' . blocked_filter_sql('m.sender_user_id', ':b1') . '
               AND ' . blocked_filter_sql('m.recipient_user_id', ':b2') . '
             ORDER BY m.id DESC LIMIT 100'
        );
        $last->execute([':u' => $uid, ':u2' => $uid, ':b1' => $uid, ':b2' => $uid]);
        $rows = $last->fetchAll();

        $unread = $pdo->prepare(
            'SELECT m.thread_code, COUNT(*) AS c FROM dm_messages m
             LEFT JOIN dm_thread_reads r ON r.user_id = :u AND r.thread_code = m.thread_code
             WHERE m.recipient_user_id = :u2 AND m.moderation_state = "VISIBLE"
               AND m.id > COALESCE(r.last_read_message_id, 0)
             GROUP BY m.thread_code'
        );
        $unread->execute([':u' => $uid, ':u2' => $uid]);
        $unreadBy = array_column($unread->fetchAll(), 'c', 'thread_code');

        $others = array_map(static fn(array $r): int => (int)$r['sender_user_id'] === $uid
            ? (int)$r['recipient_user_id'] : (int)$r['sender_user_id'], $rows);
        $people = dm_people($pdo, $others);
        $threadOf = [];
        foreach ($rows as $i => $r) {
            $threadOf[$others[$i]] = (string)$r['thread_code'];
        }
        $isRequest = dm_requests_for($pdo, $user, $threadOf, $people);
        $declined  = [];
        if ($threadOf !== []) {
            $in = implode(',', array_fill(0, count($threadOf), '?'));
            $d  = $pdo->prepare("SELECT thread_code, message_id FROM dm_thread_states WHERE user_id = ? AND state = 'DECLINED' AND thread_code IN ($in)");
            $d->execute([$uid, ...array_values($threadOf)]);
            $declined = array_column($d->fetchAll(), 'message_id', 'thread_code');
        }

        $mutedSet = dm_muted_threads($pdo, $uid, array_values($threadOf));
        $threads = [];
        $requestCount = 0;
        foreach ($rows as $i => $r) {
            $code = (string)$r['thread_code'];
            if (dm_declined_hidden(isset($declined[$code]) ? 'DECLINED' : null, (int)($declined[$code] ?? 0), (int)$r['id'])) {
                continue;
            }
            $req = $isRequest[$others[$i]] ?? false;
            $requestCount += $req ? 1 : 0;
            $threads[] = [
                'isRequest'   => $req,
                'muted'       => isset($mutedSet[$code]),
                'threadCode'  => e($code),
                'other'       => $people[$others[$i]] ?? dm_person_from_row(null, $others[$i]),
                'lastMessage' => e(dm_preview((string)$r['message_body'])),
                'lastAt'      => e((string)$r['created_at']),
                'lastMine'    => (int)$r['sender_user_id'] === $uid,
                'unread'      => (int)($unreadBy[$code] ?? 0),
            ];
        }
        // The badge counts the main box; requests are counted on their own, muted threads not at all.
        json_response(['status' => 'ok', 'threads' => $threads, 'totalUnread' => dm_badge_unread($threads), 'requestCount' => $requestCount]);
    }

    $threadCode = trim((string)($_GET['threadCode'] ?? ''));
    $parts      = dm_thread_participants($threadCode);
    // Anti-IDOR: only the two participants may read a thread.
    if ($parts === null || !in_array($uid, $parts, true)) {
        json_response(['status' => 'error', 'message' => 'Sohbet bulunamadı.'], 404);
    }
    $otherId = $parts[0] === $uid ? $parts[1] : $parts[0];
    // A block ends the conversation both ways, also through a direct link.
    if (is_blocked_between($pdo, $uid, $otherId)) {
        json_response(['status' => 'error', 'message' => 'Bu sohbet kullanılamıyor.'], 403);
    }
    // afterId: only newer (polling). beforeId: older history, one page at a
    // time; hasMore tells the app whether to offer another page.
    $afterId  = max(0, (int)($_GET['afterId'] ?? 0));
    $beforeId = max(0, (int)($_GET['beforeId'] ?? 0));
    $stmt = $pdo->prepare(
        DM_MESSAGE_SELECT . '
         WHERE m.thread_code = :t AND m.id > :after AND (:before = 0 OR m.id < :before2) AND m.moderation_state = "VISIBLE"
         ORDER BY m.id DESC LIMIT 101'
    );
    $stmt->execute([':t' => $threadCode, ':after' => $afterId, ':before' => $beforeId, ':before2' => $beforeId]);
    $rows    = $stmt->fetchAll();
    $hasMore = count($rows) > 100;
    $messages = array_reverse(dm_message_rows($pdo, array_slice($rows, 0, 100), $uid));
    $people  = dm_people($pdo, [$otherId]);
    json_response([
        'status'          => 'ok',
        'messages'        => $messages,
        'hasMore'         => $hasMore,
        'other'           => $people[$otherId] ?? dm_person_from_row(null, $otherId),
        'contactRevealed' => dm_contact_revealed($pdo, $uid, $otherId),
        'isRequest'       => dm_requests_for($pdo, $user, [$otherId => $threadCode], $people)[$otherId] ?? false,
        'muted'           => isset(dm_muted_threads($pdo, $uid, [$threadCode])[$threadCode]),
    ]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
$action = (string)($payload['action'] ?? 'send');

if ($action === 'read') {
    $threadCode = trim((string)($payload['threadCode'] ?? ''));
    $parts      = dm_thread_participants($threadCode);
    $lastId     = max(0, (int)($payload['lastMessageId'] ?? 0));
    if ($parts === null || !in_array($uid, $parts, true)) {
        json_response(['status' => 'error', 'message' => 'Sohbet bulunamadı.'], 404);
    }
    // Never past the newest message of the thread (a forged id would hide
    // unread messages for good); GREATEST: never backwards either.
    $mx = $pdo->prepare('SELECT COALESCE(MAX(id), 0) FROM dm_messages WHERE thread_code = :t');
    $mx->execute([':t' => $threadCode]);
    $lastId = min($lastId, (int)$mx->fetchColumn());
    $pdo->prepare(
        'INSERT INTO dm_thread_reads (user_id, thread_code, last_read_message_id) VALUES (:u, :t, :id)
         ON DUPLICATE KEY UPDATE last_read_message_id = GREATEST(last_read_message_id, VALUES(last_read_message_id))'
    )->execute([':u' => $uid, ':t' => $threadCode, ':id' => $lastId]);
    json_response(['status' => 'ok']);
}

if ($action === 'react') {
    enforce_waf_rate_limit('dm_react', 60, 60);
    $messageId = (int)($payload['messageId'] ?? 0);
    $emoji     = $payload['emoji'] ?? null;
    if ($emoji !== null && !dm_reaction_ok($emoji)) {
        json_response(['status' => 'error', 'message' => 'Geçersiz tepki.'], 400);
    }
    $q = $pdo->prepare('SELECT thread_code FROM dm_messages WHERE id = :id AND moderation_state = "VISIBLE"');
    $q->execute([':id' => $messageId]);
    $parts = dm_thread_participants((string)($q->fetchColumn() ?: ''));
    // Anti-IDOR: same answer for "missing" and "not your thread".
    if ($parts === null || !in_array($uid, $parts, true)) {
        json_response(['status' => 'error', 'message' => 'Mesaj bulunamadı.'], 404);
    }
    if ($emoji === null) {
        $pdo->prepare('DELETE FROM dm_message_reactions WHERE message_id = :m AND user_id = :u')
            ->execute([':m' => $messageId, ':u' => $uid]);
    } else {
        $pdo->prepare('INSERT INTO dm_message_reactions (message_id, user_id, emoji) VALUES (:m, :u, :e)
             ON DUPLICATE KEY UPDATE emoji = VALUES(emoji), created_at = CURRENT_TIMESTAMP')
            ->execute([':m' => $messageId, ':u' => $uid, ':e' => $emoji]);
    }
    $r = $pdo->prepare('SELECT message_id, user_id, emoji FROM dm_message_reactions WHERE message_id = :m');
    $r->execute([':m' => $messageId]);
    json_response(['status' => 'ok', 'messageId' => $messageId, 'reactions' => dm_reaction_summary($r->fetchAll(), $uid)[$messageId] ?? []]);
}

if ($action === 'request') {
    $threadCode = trim((string)($payload['threadCode'] ?? ''));
    $decision   = (string)($payload['decision'] ?? '');
    $parts      = dm_thread_participants($threadCode);
    if ($parts === null || !in_array($uid, $parts, true)) {
        json_response(['status' => 'error', 'message' => 'Sohbet bulunamadı.'], 404);
    }
    if (!in_array($decision, ['accept', 'decline'], true)) {
        json_response(['status' => 'error', 'message' => 'Geçersiz işlem.'], 400);
    }
    $last = $pdo->prepare('SELECT COALESCE(MAX(id), 0) FROM dm_messages WHERE thread_code = :t');
    $last->execute([':t' => $threadCode]);
    $pdo->prepare('INSERT INTO dm_thread_states (user_id, thread_code, state, message_id) VALUES (:u, :t, :s, :m)
         ON DUPLICATE KEY UPDATE state = VALUES(state), message_id = VALUES(message_id)')
        ->execute([':u' => $uid, ':t' => $threadCode, ':s' => $decision === 'accept' ? 'ACCEPTED' : 'DECLINED', ':m' => (int)$last->fetchColumn()]);
    log_security_audit($decision === 'accept' ? 'DM_REQUEST_ACCEPTED' : 'DM_REQUEST_DECLINED', 'DM_THREAD', $threadCode);
    json_response(['status' => 'ok', 'threadCode' => $threadCode, 'decision' => $decision]);
}

if ($action === 'mute') {
    $threadCode = trim((string)($payload['threadCode'] ?? ''));
    $parts      = dm_thread_participants($threadCode);
    if ($parts === null || !in_array($uid, $parts, true)) {
        json_response(['status' => 'error', 'message' => 'Sohbet bulunamadı.'], 404);
    }
    $muted = ($payload['muted'] ?? null) === true;
    dm_set_muted($pdo, $uid, $threadCode, $muted);
    json_response(['status' => 'ok', 'threadCode' => $threadCode, 'muted' => $muted]);
}

if ($action !== 'send') {
    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

enforce_waf_rate_limit('dm_send', 30, 60);
$recipientId = (int)($payload['recipientUserId'] ?? 0);
$messageType = strtoupper(trim((string)($payload['messageType'] ?? 'TEXT')));
$totalTl     = max(0.0, (float)($payload['proformaTotalTl'] ?? 0));
if (!in_array($messageType, ['TEXT', 'PROFORMA_ESCROW_CARD', 'LOCATION_PIN', 'PHOTO'], true)) {
    $messageType = 'TEXT';
}

try {
    $body = dm_send_body((string)($payload['messageBody'] ?? ''), $messageType);
} catch (InvalidArgumentException $ex) {
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}
if ($recipientId <= 0 || $recipientId === $uid) {
    json_response(['status' => 'error', 'message' => 'Geçersiz alıcı.'], 400);
}
$rcpt = $pdo->prepare('SELECT id, is_active, role FROM users WHERE id = :id LIMIT 1');
$rcpt->execute([':id' => $recipientId]);
$recipient = $rcpt->fetch();
if (!$recipient || (int)$recipient['is_active'] !== 1) {
    // Deleted accounts keep their row with is_active = 0: the thread stays
    // readable, but nothing new can be sent into it.
    json_response(['status' => 'error', 'message' => 'Bu kullanıcı hesabını sildi; mesaj gönderilemez.'], 404);
}
if (is_blocked_between($pdo, $uid, $recipientId)) {
    json_response(['status' => 'error', 'message' => 'Bu kullanıcıya mesaj gönderemezsiniz.'], 403);
}
// Price cards are offers: only pros send them.
if ($messageType === 'PROFORMA_ESCROW_CARD' && $user['role'] !== 'MASTER') {
    json_response(['status' => 'error', 'message' => 'Teklif kartını yalnızca uzmanlar gönderebilir.'], 403);
}

// The client's isEscrowLocked is ignored: it used to let anyone skip masking.
$revealed = dm_contact_revealed($pdo, $uid, $recipientId);
$safeBody = $revealed ? $body : dm_mask_contact_info($body);
$threadCode = dm_thread_code($uid, $recipientId);

// Reply: the quoted message must be a visible one of this same thread.
$replyTo = null;
if (($payload['replyToMessageId'] ?? null) !== null) {
    $replyTo = (int)$payload['replyToMessageId'];
    $rq = $pdo->prepare('SELECT 1 FROM dm_messages WHERE id = :id AND thread_code = :t AND moderation_state = "VISIBLE"');
    $rq->execute([':id' => $replyTo, ':t' => $threadCode]);
    if (!$rq->fetchColumn()) {
        json_response(['status' => 'error', 'message' => 'Yanıtlanan mesaj bulunamadı.'], 404);
    }
}

// Photo: a file this user uploaded and has not sent yet (single use).
$mediaFile = null;
if ($messageType === 'PHOTO') {
    $token = (string)($payload['mediaToken'] ?? '');
    $mq = $pdo->prepare('SELECT filename FROM dm_media_uploads WHERE filename = :f AND uploader_user_id = :u AND message_id IS NULL');
    $mq->execute([':f' => $token, ':u' => $uid]);
    $mediaFile = $mq->fetchColumn() ?: null;
    if ($mediaFile === null) {
        json_response(['status' => 'error', 'message' => 'Fotoğraf bulunamadı, tekrar seçin.'], 404);
    }
}

$totalKurus = $messageType === 'PROFORMA_ESCROW_CARD' ? (int)round($totalTl * 100) : 0;
if (!is_finite($totalTl) || $totalKurus > 10_000_000 * 100) {
    json_response(['status' => 'error', 'message' => 'Teklif tutarı en fazla 10.000.000 TL olabilir.'], 400);
}
$feeKurus   = (int)round(($totalKurus * 1200) / 10000);
$netKurus   = $totalKurus - $feeKurus;

// Message, its photo link and the sender's read marker land together.
$pdo->beginTransaction();
$stmt = $pdo->prepare(
    'INSERT INTO dm_messages (
        thread_code, sender_user_id, recipient_user_id, message_type,
        message_body, reply_to_message_id, media_filename,
        proforma_total_kurus, pro_net_share_kurus, is_escrow_locked, created_at
     ) VALUES (:t, :s, :r, :type, :body, :reply, :media, :total, :net, :locked, NOW())'
);
$stmt->execute([
    ':t'      => $threadCode,
    ':s'      => $uid,
    ':r'      => $recipientId,
    ':type'   => $messageType,
    ':body'   => $safeBody,
    ':reply'  => $replyTo,
    ':media'  => $mediaFile,
    ':total'  => $totalKurus,
    ':net'    => $netKurus,
    ':locked' => $revealed ? 1 : 0,
]);
$msgId = (int)$pdo->lastInsertId();
if ($mediaFile !== null) {
    $pdo->prepare('UPDATE dm_media_uploads SET message_id = :m WHERE filename = :f')->execute([':m' => $msgId, ':f' => $mediaFile]);
}
log_security_audit('DM_MESSAGE_SENT', 'DM_THREAD', $threadCode, ['type' => $messageType, 'masked' => $safeBody !== $body]);

// Sending a message also marks the thread read for the sender.
$pdo->prepare(
    'INSERT INTO dm_thread_reads (user_id, thread_code, last_read_message_id) VALUES (:u, :t, :id)
     ON DUPLICATE KEY UPDATE last_read_message_id = GREATEST(last_read_message_id, VALUES(last_read_message_id))'
)->execute([':u' => $uid, ':t' => $threadCode, ':id' => $msgId]);
$pdo->commit();

// For the recipient this may be a message request (dm_is_request, seen from their side).
$rcptUser   = ['id' => $recipientId, 'role' => (string)($recipient['role'] ?? '')];
$rcptPeople = dm_people($pdo, [$uid]);
$asRequest  = dm_requests_for($pdo, $rcptUser, [$uid => $threadCode], $rcptPeople)[$uid] ?? false;
// A muted thread stays quiet: the message is delivered, nobody is pinged.
// Otherwise one unread notification per conversation, not one per message:
// the badge and the bell say "there is something new", the chat shows how much.
$muted = isset(dm_muted_threads($pdo, $recipientId, [$threadCode])[$threadCode]);
$already = $pdo->prepare("SELECT 1 FROM user_notifications WHERE user_id = :u AND notif_type = 'NEW_MESSAGE' AND deep_link = :l AND is_read = 0 LIMIT 1");
$already->execute([':u' => $recipientId, ':l' => '/messages/' . $threadCode]);
if (!$muted && !$already->fetchColumn()) {
    notify_user($pdo, $recipientId, 'NEW_MESSAGE', ($user['full_name'] ?? 'Bir kullanıcı') . ($asRequest ? ' sana mesaj isteği gönderdi' : ' sana mesaj gönderdi'),
        dm_preview($safeBody), '/messages/' . $threadCode);
}

$row = $pdo->prepare(DM_MESSAGE_SELECT . ' WHERE m.id = :id');
$row->execute([':id' => $msgId]);

json_response([
    'status'          => 'ok',
    'messageId'       => $msgId,
    'threadCode'      => $threadCode,
    'sanitizedBody'   => e($safeBody),
    'masked'          => $safeBody !== $body,
    'message'         => dm_message_row((array)$row->fetch(), $uid),
    'proformaTotalTl' => round($totalKurus / 100, 2),
    'proNetShareTl'   => round($netKurus / 100, 2),
], 201);
