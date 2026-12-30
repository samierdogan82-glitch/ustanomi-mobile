<?php
declare(strict_types=1);

// Run: php tests/php/reviews_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/reviews.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- validate_review_payload -------------------------------------------------
$ok = validate_review_payload('5', "  Çok   temiz\n işçilik ");
check('valid payload has no errors', $ok['errors'] === []);
check('stars cast to int', $ok['stars'] === 5);
check('comment whitespace collapsed', $ok['comment'] === 'Çok temiz işçilik');
check('empty comment becomes null', validate_review_payload(3, '   ')['comment'] === null);
check('missing comment becomes null', validate_review_payload(3, null)['comment'] === null);
check('stars 1 accepted', validate_review_payload(1, null)['errors'] === []);
check('stars 0 rejected', isset(validate_review_payload(0, null)['errors']['stars']));
check('stars 6 rejected', isset(validate_review_payload(6, null)['errors']['stars']));
check('non-numeric stars rejected', isset(validate_review_payload('beş', null)['errors']['stars']));
check('float stars rejected', isset(validate_review_payload('4.5', null)['errors']['stars']));
check('comment over 1000 chars rejected', isset(validate_review_payload(4, str_repeat('a', 1001))['errors']['comment']));
check('comment of 1000 chars accepted', validate_review_payload(4, str_repeat('a', 1000))['errors'] === []);

// --- validate_review_reply ---------------------------------------------------
check('reply normalised', validate_review_reply(" Teşekkürler,  tekrar  bekleriz ")['reply'] === 'Teşekkürler, tekrar bekleriz');
check('empty reply rejected', isset(validate_review_reply('  ')['errors']['reply']));
check('long reply rejected', isset(validate_review_reply(str_repeat('b', 1001))['errors']['reply']));

// --- review_allowed matrix ---------------------------------------------------
$released = ['id' => 9, 'customer_id' => 7, 'master_id' => 12, 'escrow_status' => 'CUSTOMER_APPROVED_RELEASED'];
check('customer of a released job may review', review_allowed($released, 7)['allowed'] === true);
check('allowed has no reason', review_allowed($released, 7)['reason'] === null);
check('pro may not review own job', review_allowed($released, 12)['allowed'] === false);
check('stranger may not review', review_allowed($released, 99)['allowed'] === false);
check('stranger gets "not found" (no job leak)', review_allowed($released, 99)['reason'] === 'İş kaydı bulunamadı.');
check('anonymous may not review', review_allowed($released, 0)['allowed'] === false);
check('missing job rejected', review_allowed(false, 7)['allowed'] === false && review_allowed(null, 7)['allowed'] === false);
check('second review rejected', review_allowed($released, 7, true)['allowed'] === false);
check('second review has its own reason', review_allowed($released, 7, true)['reason'] === 'Bu işi zaten değerlendirdiniz.');
foreach (['PENDING_PAYMENT', 'FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'DISPUTED'] as $state) {
    $job = $released;
    $job['escrow_status'] = $state;
    check("state $state not reviewable", review_allowed($job, 7)['allowed'] === false);
}
$noMaster = $released;
$noMaster['master_id'] = null;
check('job without a pro not reviewable', review_allowed($noMaster, 7)['allowed'] === false);
check('reviewable states: released or refunded', REVIEWABLE_ESCROW_STATES === ['CUSTOMER_APPROVED_RELEASED', 'REFUNDED']);
$refunded = $job;
$refunded['escrow_status'] = 'REFUNDED';
check('a refunded job can still be rated', review_allowed($refunded, 7)['allowed'] === true);
check('edit window is 30 days', REVIEW_EDIT_WINDOW_DAYS === 30);
$api = (string)file_get_contents(__DIR__ . '/../../api/reviews.php');
check('REVIEW_SELECT loads party and job columns for ownership and edit checks',
    preg_match("/const\\s+REVIEW_SELECT\\s*=\\s*'SELECT\\s+[^']*r\\.service_request_id[^']*r\\.reviewer_user_id[^']*r\\.pro_user_id/s", $api) === 1);
check('reviewer may update and delete; rating recomputed', str_contains($api, "\$action === 'update' || \$action === 'delete'")
    && str_contains($api, "SET moderation_state = \"DELETED\"") && substr_count($api, 'recompute_rating_sql()') >= 2);
check('a review older than the window cannot be changed', str_contains($api, 'REVIEW_EDIT_WINDOW_DAYS) {'));
$mig = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_20_review_edit.sql');
check('edited_at column migration + schema', str_contains($mig, 'ADD COLUMN edited_at') && str_contains((string)file_get_contents(__DIR__ . '/../../database/schema.sql'), 'edited_at DATETIME NULL'));
$up = (string)file_get_contents(__DIR__ . '/../../api/upload_document.php');
check('dispute evidence needs a job, is capped per uploader and stops after the decision',
    str_contains($up, "'JOB_REQUIRED'") && str_contains($up, "'EVIDENCE_LIMIT'") && str_contains($up, "'DISPUTE_CLOSED'") && str_contains($up, 'uploader_user_id = :u'));
$notif = (string)file_get_contents(__DIR__ . '/../../includes/notifications.php');
check('decision notification opens the dispute screen', str_contains($notif, "'/jobs/' . \$resolvedId . '/dispute'"));
$ej = (string)file_get_contents(__DIR__ . '/../../api/escrow_jobs.php');
check('jobs carry a payment reference and time (receipt)', str_contains($ej, "'payment_reference'") && str_contains($ej, "'paid_at'") && str_contains($ej, 'ESCROW_RECEIPT_COLUMNS'));
check('dispute GET carries the job itself', str_contains($ej, "'job'          => \$jobRow === null ? null : ["));

// --- review_reply_allowed ----------------------------------------------------
$review = ['id' => 3, 'pro_user_id' => 12, 'reviewer_user_id' => 7, 'reply' => null, 'moderation_state' => 'VISIBLE'];
check('pro may reply once', review_reply_allowed($review, 12)['allowed'] === true);
check('reviewer may not reply', review_reply_allowed($review, 7)['allowed'] === false);
check('stranger may not reply', review_reply_allowed($review, 5)['allowed'] === false);
check('missing review rejected', review_reply_allowed(false, 12)['allowed'] === false);
$answered = $review;
$answered['reply'] = 'Teşekkürler';
check('second reply rejected', review_reply_allowed($answered, 12)['allowed'] === false);
$hidden = $review;
$hidden['moderation_state'] = 'HIDDEN';
check('hidden review cannot be answered', review_reply_allowed($hidden, 12)['allowed'] === false);

// --- recompute_rating_sql ----------------------------------------------------
$sql = recompute_rating_sql();
check('rating sql updates pro_social_profiles', str_contains($sql, 'UPDATE pro_social_profiles'));
check('rating sql sets both columns', str_contains($sql, 'rating_avg') && str_contains($sql, 'rating_count'));
check('rating sql counts VISIBLE reviews only', substr_count($sql, 'moderation_state = "VISIBLE"') === 2);
check('rating sql binds :pro exactly once', substr_count($sql, ':pro') === 1);
check('rating sql uses double quotes inside single-quoted PHP', !str_contains($sql, "'VISIBLE'"));

// --- mask_reviewer_name / review_row -----------------------------------------
check('masks surname', mask_reviewer_name('Ahmet Yılmaz') === 'Ahmet Y.');
check('masks multi-part surname', mask_reviewer_name('Ayşe Nur Çelik') === 'Ayşe Ç.');
check('single name kept', mask_reviewer_name('Ayşe') === 'Ayşe');
check('empty name falls back', mask_reviewer_name('  ') === 'Müşteri');

$row = [
    'id' => 3, 'service_request_id' => 9, 'reviewer_user_id' => 7, 'pro_user_id' => 12,
    'reviewer_name' => 'Ahmet Yılmaz', 'stars' => '5', 'comment' => 'Harika', 'reply' => '',
    'replied_at' => null, 'created_at' => '2026-11-30 10:00:00',
];
$public = review_row($row, 99);
check('public viewer sees masked name', $public['reviewerName'] === 'Ahmet Y.');
check('empty reply is null', $public['reply'] === null && $public['mine'] === false);
check('stars cast', $public['stars'] === 5 && $public['proUserId'] === 12);
check('public viewer does not receive jobId or reviewerUserId keys',
    !array_key_exists('jobId', $public) && !array_key_exists('reviewerUserId', $public));
$ownView = review_row($row, 7);
check('reviewer sees own full name, mine flag, jobId and reviewerUserId',
    $ownView['reviewerName'] === 'Ahmet Yılmaz' && $ownView['mine'] === true
    && ($ownView['jobId'] ?? null) === 9 && ($ownView['reviewerUserId'] ?? null) === 7);
$proView = review_row($row, 12);
check('pro sees full name, jobId and reviewerUserId',
    $proView['reviewerName'] === 'Ahmet Yılmaz' && $proView['mine'] === false
    && ($proView['jobId'] ?? null) === 9 && ($proView['reviewerUserId'] ?? null) === 7);
$anonView = review_row($row, 0);
check('anonymous viewer masked and stripped of jobId/reviewerUserId',
    $anonView['reviewerName'] === 'Ahmet Y.'
    && !array_key_exists('jobId', $anonView) && !array_key_exists('reviewerUserId', $anonView));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
