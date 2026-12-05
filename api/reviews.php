<?php
declare(strict_types=1);

/**
 * Job reviews: a customer rates the pro once the escrow was released.
 *
 * GET  ?proUserId=  | ?handle=   -> visible reviews of a pro, newest first, + ratingAvg/ratingCount (public)
 * GET  ?jobId=                   -> the review of one of my jobs (customer or pro), canReview flag (auth)
 * GET  ?mine=1                   -> reviews I wrote, newest first (auth)
 * POST {action: create, jobId, stars (1-5), comment?}   customer of a CUSTOMER_APPROVED_RELEASED job, once (auth)
 * POST {action: reply, reviewId, reply}                  the reviewed pro, once (auth)
 *
 * Only VISIBLE reviews are listed and counted; moderation hides via report_content.php
 * (target type JOB_REVIEW) and the admin console.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/reviews.php';
init_secure_session();

$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$pdo    = db();

const REVIEW_SELECT = 'SELECT r.id, r.service_request_id, r.reviewer_user_id, r.pro_user_id, r.stars, r.comment,
    r.reply, r.replied_at, r.moderation_state, r.created_at, u.full_name AS reviewer_name
    FROM job_reviews r JOIN users u ON u.id = r.reviewer_user_id';

/** @return array<int, array<string,mixed>> */
function review_rows(PDOStatement $stmt, int $viewerId): array
{
    return array_map(static fn(array $r): array => review_row($r, $viewerId), $stmt->fetchAll());
}

if ($method === 'GET') {
    $me = (int)($_SESSION['user_id'] ?? 0);

    // Public: a pro's visible reviews.
    $proId  = social_id($_GET['proUserId'] ?? null);
    $handle = isset($_GET['handle']) ? normalize_handle((string)$_GET['handle']) : null;
    if ($proId !== null || $handle !== null) {
        if ($proId === null) {
            $h = $pdo->prepare('SELECT user_id FROM pro_social_profiles WHERE handle = :h LIMIT 1');
            $h->execute([':h' => $handle]);
            $proId = (int)($h->fetchColumn() ?: 0);
            if ($proId <= 0) {
                json_response(['status' => 'error', 'message' => 'Uzman bulunamadı.'], 404);
            }
        }
        $stats = $pdo->prepare('SELECT rating_avg, rating_count FROM pro_social_profiles WHERE user_id = :p LIMIT 1');
        $stats->execute([':p' => $proId]);
        $profile = $stats->fetch();
        if (!$profile) {
            json_response(['status' => 'error', 'message' => 'Uzman bulunamadı.'], 404);
        }
        $params = [':p' => $proId];
        $filter = '';
        if ($me > 0) {
            // Reviews by people I blocked (or who blocked me) stay out of my view.
            $filter        = ' AND ' . blocked_filter_sql('r.reviewer_user_id', ':me');
            $params[':me'] = $me;
        }
        $stmt = $pdo->prepare(REVIEW_SELECT . '
             WHERE r.pro_user_id = :p AND r.moderation_state = "VISIBLE"' . $filter . '
             ORDER BY r.id DESC LIMIT 50');
        $stmt->execute($params);
        json_response([
            'status'      => 'ok',
            'proUserId'   => $proId,
            'ratingAvg'   => round((float)$profile['rating_avg'], 2),
            'ratingCount' => (int)$profile['rating_count'],
            'reviews'     => review_rows($stmt, $me),
        ]);
    }

    $user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
    $uid  = (int)$user['id'];

    if (((string)($_GET['mine'] ?? '0')) === '1') {
        $stmt = $pdo->prepare(REVIEW_SELECT . '
             WHERE r.reviewer_user_id = :u AND r.moderation_state <> "DELETED"
             ORDER BY r.id DESC LIMIT 200');
        $stmt->execute([':u' => $uid]);
        json_response(['status' => 'ok', 'reviews' => review_rows($stmt, $uid)]);
    }

    $jobId = social_id($_GET['jobId'] ?? null);
    if ($jobId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz iş.'], 400);
    }
    $j = $pdo->prepare('SELECT id, customer_id, master_id, escrow_status FROM service_requests WHERE id = :id LIMIT 1');
    $j->execute([':id' => $jobId]);
    $job = $j->fetch();
    $isParty = $job && ($uid === (int)$job['customer_id'] || $uid === (int)($job['master_id'] ?? 0));
    if (!$isParty && $user['role'] !== 'ADMIN') {
        json_response(['status' => 'error', 'message' => 'İş kaydı bulunamadı.'], 404);
    }
    $stmt = $pdo->prepare(REVIEW_SELECT . ' WHERE r.service_request_id = :j AND r.moderation_state <> "DELETED" LIMIT 1');
    $stmt->execute([':j' => $jobId]);
    $row = $stmt->fetch();
    json_response([
        'status'    => 'ok',
        'review'    => $row ? review_row($row, $uid) : null,
        'canReview' => review_allowed($job, $uid, $row !== false)['allowed'],
    ]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$uid    = (int)$user['id'];
$action = (string)($payload['action'] ?? 'create');

if ($action === 'create') {
    enforce_waf_rate_limit('review_create', 20, 3600);
    $jobId = social_id($payload['jobId'] ?? null);
    if ($jobId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz iş.'], 400);
    }
    $v = validate_review_payload($payload['stars'] ?? null, $payload['comment'] ?? null);
    if ($v['errors'] !== []) {
        json_response(['status' => 'error', 'message' => e(reset($v['errors'])), 'errors' => $v['errors']], 400);
    }

    $pdo->beginTransaction();
    try {
        $j = $pdo->prepare('SELECT id, customer_id, master_id, title, escrow_status FROM service_requests WHERE id = :id LIMIT 1 FOR UPDATE');
        $j->execute([':id' => $jobId]);
        $job = $j->fetch();
        $dup = $pdo->prepare('SELECT 1 FROM job_reviews WHERE service_request_id = :j LIMIT 1');
        $dup->execute([':j' => $jobId]);
        $gate = review_allowed($job, $uid, (bool)$dup->fetchColumn());
        if (!$gate['allowed']) {
            $pdo->rollBack();
            log_security_audit('REVIEW_BLOCKED', 'SERVICE_REQUEST', (string)$jobId, ['reason' => $gate['reason']]);
            json_response(['status' => 'error', 'message' => e((string)$gate['reason'])], 403);
        }
        $proId = (int)$job['master_id'];
        $ins = $pdo->prepare(
            'INSERT INTO job_reviews (service_request_id, reviewer_user_id, pro_user_id, stars, comment, created_at)
             VALUES (:j, :u, :p, :s, :c, UTC_TIMESTAMP())'
        );
        $ins->execute([':j' => $jobId, ':u' => $uid, ':p' => $proId, ':s' => $v['stars'], ':c' => $v['comment']]);
        $reviewId = (int)$pdo->lastInsertId();
        $pdo->prepare(recompute_rating_sql())->execute([':pro' => $proId]);
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    log_security_audit('REVIEW_CREATED', 'JOB_REVIEW', (string)$reviewId, ['job_id' => $jobId, 'stars' => $v['stars']]);

    $h = $pdo->prepare('SELECT handle FROM pro_social_profiles WHERE user_id = :p LIMIT 1');
    $h->execute([':p' => $proId]);
    $proHandle = (string)($h->fetchColumn() ?: '');
    notify_user($pdo, $proId, 'JOB_STATUS',
        ($user['full_name'] ?? 'Müşteri') . ' işini ' . $v['stars'] . ' yıldızla değerlendirdi',
        mb_substr((string)($v['comment'] ?? (string)$job['title']), 0, 120),
        $proHandle !== '' ? '/pro/' . ltrim($proHandle, '@') : '/jobs');

    $sel = $pdo->prepare(REVIEW_SELECT . ' WHERE r.id = :id');
    $sel->execute([':id' => $reviewId]);
    $row = $sel->fetch();
    json_response(['status' => 'ok', 'review' => $row ? review_row($row, $uid) : null], 201);
}

// action=update / delete: the reviewer changes or removes their own review.
if ($action === 'update' || $action === 'delete') {
    enforce_waf_rate_limit('review_update', 30, 3600);
    $reviewId = social_id($payload['reviewId'] ?? null);
    if ($reviewId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz değerlendirme.'], 400);
    }
    $v = $action === 'update' ? validate_review_payload($payload['stars'] ?? null, $payload['comment'] ?? null) : ['errors' => []];
    if ($v['errors'] !== []) {
        json_response(['status' => 'error', 'message' => e(reset($v['errors'])), 'errors' => $v['errors']], 400);
    }
    $pdo->beginTransaction();
    try {
        $q = $pdo->prepare('SELECT id, pro_user_id, reviewer_user_id, moderation_state, created_at FROM job_reviews WHERE id = :id LIMIT 1 FOR UPDATE');
        $q->execute([':id' => $reviewId]);
        $review = $q->fetch();
        // Same answer for "missing" and "not yours".
        if (!$review || (int)$review['reviewer_user_id'] !== $uid || $review['moderation_state'] !== 'VISIBLE') {
            $pdo->rollBack();
            json_response(['status' => 'error', 'message' => 'Değerlendirme bulunamadı.'], 404);
        }
        $ageDays = (time() - strtotime((string)$review['created_at'] . ' UTC')) / 86400;
        if ($action === 'update' && $ageDays > REVIEW_EDIT_WINDOW_DAYS) {
            $pdo->rollBack();
            json_response(['status' => 'error', 'message' => 'Değerlendirme ' . REVIEW_EDIT_WINDOW_DAYS . ' gün sonra değiştirilemez.'], 409);
        }
        if ($action === 'update') {
            $pdo->prepare('UPDATE job_reviews SET stars = :s, comment = :c, edited_at = UTC_TIMESTAMP() WHERE id = :id')
                ->execute([':s' => $v['stars'], ':c' => $v['comment'], ':id' => $reviewId]);
        } else {
            $pdo->prepare('UPDATE job_reviews SET moderation_state = "DELETED" WHERE id = :id')->execute([':id' => $reviewId]);
        }
        $pdo->prepare(recompute_rating_sql())->execute([':pro' => (int)$review['pro_user_id']]);
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    log_security_audit($action === 'update' ? 'REVIEW_UPDATED' : 'REVIEW_DELETED', 'JOB_REVIEW', (string)$reviewId);
    if ($action === 'delete') {
        json_response(['status' => 'ok', 'reviewId' => $reviewId, 'deleted' => true]);
    }
    $sel = $pdo->prepare(REVIEW_SELECT . ' WHERE r.id = :id');
    $sel->execute([':id' => $reviewId]);
    $row = $sel->fetch();
    json_response(['status' => 'ok', 'review' => $row ? review_row($row, $uid) : null]);
}

if ($action === 'reply') {
    enforce_waf_rate_limit('review_reply', 30, 3600);
    $reviewId = social_id($payload['reviewId'] ?? null);
    if ($reviewId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz değerlendirme.'], 400);
    }
    $v = validate_review_reply($payload['reply'] ?? null);
    if ($v['errors'] !== []) {
        json_response(['status' => 'error', 'message' => e(reset($v['errors'])), 'errors' => $v['errors']], 400);
    }
    $pdo->beginTransaction();
    try {
        $q = $pdo->prepare('SELECT id, pro_user_id, reviewer_user_id, reply, moderation_state FROM job_reviews WHERE id = :id LIMIT 1 FOR UPDATE');
        $q->execute([':id' => $reviewId]);
        $review = $q->fetch();
        $gate = review_reply_allowed($review, $uid);
        if (!$gate['allowed']) {
            $pdo->rollBack();
            // Same answer for "missing" and "not yours": review ids do not leak.
            json_response(['status' => 'error', 'message' => e((string)$gate['reason'])],
                $gate['reason'] === 'Değerlendirme bulunamadı.' ? 404 : 409);
        }
        $pdo->prepare('UPDATE job_reviews SET reply = :r, replied_at = UTC_TIMESTAMP() WHERE id = :id AND reply IS NULL')
            ->execute([':r' => $v['reply'], ':id' => $reviewId]);
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    log_security_audit('REVIEW_REPLIED', 'JOB_REVIEW', (string)$reviewId);
    notify_user($pdo, (int)$review['reviewer_user_id'], 'JOB_STATUS',
        ($user['full_name'] ?? 'Uzman') . ' değerlendirmene yanıt verdi', mb_substr($v['reply'], 0, 120), '/jobs');

    $sel = $pdo->prepare(REVIEW_SELECT . ' WHERE r.id = :id');
    $sel->execute([':id' => $reviewId]);
    $row = $sel->fetch();
    json_response(['status' => 'ok', 'review' => $row ? review_row($row, $uid) : null]);
}

json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
