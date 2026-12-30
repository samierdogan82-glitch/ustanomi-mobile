<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/post_gifts.php';

/**
 * Gifts on a showcase post (includes/post_gifts.php).
 *
 *   GET  ?postId=   level + progress + the cluster's ladder (locked flags) + totals
 *   POST {postId, giftCode, quantity?, note?}  send a gift (closed until the
 *        jeton wallet exists: 503 POST_GIFTS_UNAVAILABLE, nothing is written)
 */

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

/** The post with what the level depends on; null when missing or hidden. */
function post_gift_load(PDO $pdo, int $postId): ?array
{
    $q = $pdo->prepare(
        'SELECT t.id, t.author_user_id, t.cluster_code, t.likes_count, t.work_requests_count,
                t.total_gift_coins, u.is_verified_master, u.is_suspended
         FROM talent_posts t
         JOIN users u ON u.id = t.author_user_id
         WHERE t.id = :id AND t.moderation_state = "VISIBLE"
         LIMIT 1'
    );
    $q->execute([':id' => $postId]);
    $row = $q->fetch();
    if ($row === false || (int)($row['is_suspended'] ?? 0) === 1) {
        return null;
    }
    return $row;
}

if ($method === 'GET') {
    $postId = (int)($_GET['postId'] ?? 0);
    $post   = $postId > 0 ? post_gift_load(db(), $postId) : null;
    if ($post === null) {
        json_response(['status' => 'error', 'message' => 'Paylaşım bulunamadı.'], 404);
    }
    $progress = post_gift_progress(
        (int)$post['likes_count'],
        (int)$post['work_requests_count'],
        (int)$post['is_verified_master'] === 1
    );
    json_response([
        'status'         => 'ok',
        'postId'         => (int)$post['id'],
        'clusterCode'    => e((string)$post['cluster_code']),
        'totalGiftCoins' => (int)$post['total_gift_coins'],
        'sendingEnabled' => post_gifts_sending_enabled(),
        'gifts'          => post_gift_catalog((string)$post['cluster_code'], $progress['level']),
    ] + $progress);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);

// Fail closed until gifts are paid from a jeton wallet (see post_gifts_sending_enabled()).
if (!post_gifts_sending_enabled()) {
    json_response(['status' => 'error', 'errorCode' => 'POST_GIFTS_UNAVAILABLE',
        'message' => 'Hediye gönderimi jeton cüzdanı açıldığında başlayacak.'], 503);
}
$payload = read_json_body();
require_valid_csrf($payload);
enforce_waf_rate_limit('post_gift', 60, 3600);

$postId   = (int)($payload['postId'] ?? 0);
$giftCode = strtoupper(trim((string)($payload['giftCode'] ?? '')));
$quantity = min(100, max(1, (int)($payload['quantity'] ?? 1)));
$rawNote  = trim((string)($payload['note'] ?? ''));

$pdo  = db();
$post = $postId > 0 ? post_gift_load($pdo, $postId) : null;
if ($post === null) {
    json_response(['status' => 'error', 'message' => 'Paylaşım bulunamadı.'], 404);
}
if ((int)$post['author_user_id'] === (int)$user['id']) {
    json_response(['status' => 'error', 'message' => 'Kendi paylaşımına hediye gönderemezsin.'], 403);
}
$level = post_gift_level((int)$post['likes_count'], (int)$post['work_requests_count'], (int)$post['is_verified_master'] === 1);
if (!post_gift_allowed($giftCode, (string)$post['cluster_code'], $level)) {
    json_response(['status' => 'error', 'errorCode' => 'POST_GIFT_LOCKED',
        'message' => 'Bu hediye bu paylaşımın seviyesinde henüz açık değil.'], 400);
}

$gift        = LIVE_GIFT_CATALOG[$giftCode];
$split       = post_gift_split((int)$gift['coins'], $quantity);
$receiptCode = 'PGF-' . $postId . '-' . bin2hex(random_bytes(4));
$safeNote    = preg_replace('/\b(?:\+?90|0)?5\d{2}[\s-]?\d{3}[\s-]?\d{2}[\s-]?\d{2}\b/', '+905**[KVKK]**', $rawNote) ?? $rawNote;

$pdo->beginTransaction();
try {
    $pdo->prepare(
        'INSERT INTO post_gift_transactions (
            receipt_code, talent_post_id, sender_user_id, pro_user_id,
            cluster_code, gift_code, gift_tier, post_level, quantity, total_coins,
            gross_amount_kurus, creator_net_kurus, platform_fee_kurus, supporter_note, created_at
         ) VALUES (
            :rcode, :pid, :uid, :proid,
            :cluster, :gcode, :gtier, :level, :qty, :coins,
            :gross, :net, :fee, :note, NOW()
         )'
    )->execute([
        ':rcode'   => $receiptCode,
        ':pid'     => $postId,
        ':uid'     => $user['id'],
        ':proid'   => $post['author_user_id'],
        ':cluster' => $gift['cluster'] === 'ALL' ? (string)$post['cluster_code'] : $gift['cluster'],
        ':gcode'   => $giftCode,
        ':gtier'   => $gift['tier'],
        ':level'   => $level,
        ':qty'     => $quantity,
        ':coins'   => $split['totalCoins'],
        ':gross'   => $split['grossKurus'],
        ':net'     => $split['creatorNetKurus'],
        ':fee'     => $split['platformFeeKurus'],
        ':note'    => mb_substr($safeNote, 0, 240),
    ]);
    $pdo->prepare('UPDATE talent_posts SET total_gift_coins = total_gift_coins + :coins WHERE id = :id')
        ->execute([':coins' => $split['totalCoins'], ':id' => $postId]);
    $pdo->commit();
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    throw $e;
}

log_security_audit('POST_GIFT_SENT', 'TALENT_POST', (string)$postId, [
    'receipt' => $receiptCode,
    'gift'    => $giftCode,
    'coins'   => $split['totalCoins'],
]);

json_response([
    'status'        => 'ok',
    'receiptCode'   => $receiptCode,
    'giftCode'      => $giftCode,
    'giftTitle'     => $gift['title'],
    'quantity'      => $quantity,
    'totalCoins'    => $split['totalCoins'],
    'grossTl'       => round($split['grossKurus'] / 100, 2),
    'creatorNetTl'  => round($split['creatorNetKurus'] / 100, 2),
    'platformFeeTl' => round($split['platformFeeKurus'] / 100, 2),
], 201);
