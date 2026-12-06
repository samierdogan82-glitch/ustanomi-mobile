<?php
declare(strict_types=1);

/**
 * Job review helpers shared by api/reviews.php (and admin moderation).
 * Pure functions: unit-tested without a database (tests/php/reviews_test.php).
 *
 * A customer rates the pro once per job after releasing the escrow; the pro
 * answers once. Only VISIBLE reviews count towards pro_social_profiles
 * rating_avg / rating_count.
 */

const REVIEW_COMMENT_MAX_CHARS = 1000; // job_reviews.comment / reply VARCHAR(1000)
const REVIEW_STARS_MIN = 1;
const REVIEW_STARS_MAX = 5;

/** service_requests.escrow_status values a job must be in before it can be reviewed. */
// A refunded job was still a job the customer went through; they may rate it.
const REVIEWABLE_ESCROW_STATES = ['CUSTOMER_APPROVED_RELEASED', 'REFUNDED'];

/** Days during which the reviewer may still change the stars / text. */
const REVIEW_EDIT_WINDOW_DAYS = 30;

/**
 * Validates the stars + optional comment of a new review.
 *
 * @return array{errors: array<string,string>, stars: int, comment: ?string}
 *         errors is empty when the payload is fine; messages are user-facing Turkish.
 */
function validate_review_payload(mixed $stars, mixed $comment): array
{
    $errors = [];
    $starsInt = filter_var($stars, FILTER_VALIDATE_INT, [
        'options' => ['min_range' => REVIEW_STARS_MIN, 'max_range' => REVIEW_STARS_MAX],
    ]);
    if ($starsInt === false || $starsInt === null) {
        $errors['stars'] = 'Lütfen 1 ile 5 arasında bir puan verin.';
        $starsInt = 0;
    }
    $text = trim(preg_replace('/\s+/u', ' ', (string)($comment ?? '')) ?? '');
    if (mb_strlen($text) > REVIEW_COMMENT_MAX_CHARS) {
        $errors['comment'] = 'Yorum en fazla ' . REVIEW_COMMENT_MAX_CHARS . ' karakter olabilir.';
    }
    $clean = $text === '' ? null : mb_substr($text, 0, REVIEW_COMMENT_MAX_CHARS);
    if ($clean !== null && function_exists('mask_phone_numbers')) {
        $clean = mask_phone_numbers($clean);
    }
    return [
        'errors'  => $errors,
        'stars'   => (int)$starsInt,
        'comment' => $clean,
    ];
}

/**
 * Normalises the pro's reply text; empty or too long is an error.
 *
 * @return array{errors: array<string,string>, reply: string}
 */
function validate_review_reply(mixed $reply): array
{
    $text = trim(preg_replace('/\s+/u', ' ', (string)($reply ?? '')) ?? '');
    $errors = [];
    if ($text === '') {
        $errors['reply'] = 'Yanıt boş olamaz.';
    } elseif (mb_strlen($text) > REVIEW_COMMENT_MAX_CHARS) {
        $errors['reply'] = 'Yanıt en fazla ' . REVIEW_COMMENT_MAX_CHARS . ' karakter olabilir.';
    }
    $clean = mb_substr($text, 0, REVIEW_COMMENT_MAX_CHARS);
    if ($clean !== '' && function_exists('mask_phone_numbers')) {
        $clean = mask_phone_numbers($clean);
    }
    return ['errors' => $errors, 'reply' => $clean];
}

/**
 * May $viewerId review this job? Only the job's customer, once the escrow was
 * released to the pro, and only once per job.
 *
 * @param array|false|null $job       service_requests row: customer_id, master_id, escrow_status
 * @param bool             $hasReview a job_reviews row already exists for the job
 * @return array{allowed: bool, reason: ?string} reason is a user-facing Turkish message
 */
function review_allowed(array|false|null $job, int $viewerId, bool $hasReview = false): array
{
    if (!is_array($job) || $viewerId <= 0) {
        return ['allowed' => false, 'reason' => 'İş kaydı bulunamadı.'];
    }
    if ((int)($job['customer_id'] ?? 0) !== $viewerId) {
        // The pro (or a stranger) gets the same answer as "missing": no job ids leak.
        return ['allowed' => false, 'reason' => 'İş kaydı bulunamadı.'];
    }
    if ((int)($job['master_id'] ?? 0) <= 0) {
        return ['allowed' => false, 'reason' => 'Bu işe henüz uzman atanmadı.'];
    }
    if (!in_array((string)($job['escrow_status'] ?? ''), REVIEWABLE_ESCROW_STATES, true)) {
        return ['allowed' => false, 'reason' => 'Değerlendirme için önce işi onaylayıp ödemeyi serbest bırakmalısınız.'];
    }
    if ($hasReview) {
        return ['allowed' => false, 'reason' => 'Bu işi zaten değerlendirdiniz.'];
    }
    return ['allowed' => true, 'reason' => null];
}

/**
 * May $viewerId answer this review? Only the reviewed pro, once, while visible.
 *
 * @param array|false|null $review job_reviews row: pro_user_id, reply, moderation_state
 * @return array{allowed: bool, reason: ?string}
 */
function review_reply_allowed(array|false|null $review, int $viewerId): array
{
    if (!is_array($review) || $viewerId <= 0 || (int)($review['pro_user_id'] ?? 0) !== $viewerId) {
        return ['allowed' => false, 'reason' => 'Değerlendirme bulunamadı.'];
    }
    if ((string)($review['moderation_state'] ?? 'VISIBLE') !== 'VISIBLE') {
        return ['allowed' => false, 'reason' => 'Değerlendirme bulunamadı.'];
    }
    if (($review['reply'] ?? null) !== null && (string)$review['reply'] !== '') {
        return ['allowed' => false, 'reason' => 'Bu değerlendirmeyi zaten yanıtladınız.'];
    }
    return ['allowed' => true, 'reason' => null];
}

/**
 * UPDATE that refreshes one pro's rating_avg / rating_count from the VISIBLE
 * reviews. Bind :pro once. Average is rounded to 2 decimals (DECIMAL(3,2)).
 */
function recompute_rating_sql(): string
{
    return 'UPDATE pro_social_profiles p
            SET p.rating_avg = (SELECT COALESCE(ROUND(AVG(r.stars), 2), 0) FROM job_reviews r
                                WHERE r.pro_user_id = p.user_id AND r.moderation_state = "VISIBLE"),
                p.rating_count = (SELECT COUNT(*) FROM job_reviews r
                                  WHERE r.pro_user_id = p.user_id AND r.moderation_state = "VISIBLE")
            WHERE p.user_id = :pro';
}

/**
 * "Ahmet Yılmaz" -> "Ahmet Y." so other customers see who reviewed without the
 * full name; the reviewer and the pro see the full name (they already know it).
 */
function mask_reviewer_name(string $fullName): string
{
    $parts = preg_split('/\s+/u', trim($fullName), -1, PREG_SPLIT_NO_EMPTY) ?: [];
    if ($parts === []) {
        return 'Müşteri';
    }
    if (count($parts) === 1) {
        return $parts[0];
    }
    $last = $parts[count($parts) - 1];
    return $parts[0] . ' ' . mb_substr($last, 0, 1) . '.';
}

/**
 * One job_reviews row (joined with the reviewer's users.full_name) as the app
 * expects it. Names are masked unless the viewer is the reviewer or the pro.
 *
 * @param array<string,mixed> $r
 * @return array<string,mixed>
 */
function review_row(array $r, int $viewerId): array
{
    $reviewerId = (int)($r['reviewer_user_id'] ?? 0);
    $proId      = (int)($r['pro_user_id'] ?? 0);
    $fullName   = (string)($r['reviewer_name'] ?? '');
    $showFull   = $viewerId > 0 && ($viewerId === $reviewerId || $viewerId === $proId);
    $out = [
        'id' => (int)($r['id'] ?? 0),
    ];
    if ($showFull) {
        $out['jobId']          = (int)($r['service_request_id'] ?? 0);
        $out['reviewerUserId'] = $reviewerId;
    }
    $commentText = isset($r['comment']) && $r['comment'] !== '' ? (string)$r['comment'] : null;
    $replyText   = isset($r['reply']) && $r['reply'] !== '' ? (string)$r['reply'] : null;
    if (function_exists('mask_phone_numbers')) {
        if ($commentText !== null) {
            $commentText = mask_phone_numbers($commentText);
        }
        if ($replyText !== null) {
            $replyText = mask_phone_numbers($replyText);
        }
    }
    return $out + [
        'proUserId'    => $proId,
        'reviewerName' => $showFull ? $fullName : mask_reviewer_name($fullName),
        'stars'        => (int)($r['stars'] ?? 0),
        'comment'      => $commentText,
        'reply'        => $replyText,
        'repliedAt'    => isset($r['replied_at']) ? (string)$r['replied_at'] : null,
        'createdAt'    => (string)($r['created_at'] ?? ''),
        'mine'         => $viewerId > 0 && $viewerId === $reviewerId,
    ];
}
