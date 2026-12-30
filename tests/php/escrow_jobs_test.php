<?php
declare(strict_types=1);

// Run: php tests/php/escrow_jobs_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/escrow-jobs.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$lead = [
    'owner_customer_id' => 7,
    'service_title'     => 'Sigorta panosu yenileme',
    'category'          => 'Elektrik',
    'city'              => 'İstanbul',
    'details'           => 'Eski tip sigortalar otomatiğe çevrilecek.',
];
$offer = ['pro_user_id' => 12];
$row = checkout_job_row($lead, $offer, 165000, 'JOB-5-9');

check('job code kept', $row['request_code'] === 'JOB-5-9');
check('customer is lead owner', $row['customer_id'] === 7);
check('master is offer pro', $row['master_id'] === 12);
check('amount in kuruş', $row['agreed_amount_cents'] === 165000);
check('starts with funds held', $row['escrow_status'] === 'FUNDS_HELD_IN_POOL');
check('title and description copied', $row['title'] === 'Sigorta panosu yenileme' && str_starts_with((string)$row['description'], 'Eski tip'));
check('description falls back to title', checkout_job_row(['service_title' => 'Boya', 'owner_customer_id' => 1], $offer, 100, 'J')['description'] === 'Boya');
check('job code truncated to column width', mb_strlen(checkout_job_row($lead, $offer, 100, str_repeat('X', 40))['request_code']) === 32);

$threw = false;
try {
    checkout_job_row($lead, $offer, 0, 'J');
} catch (InvalidArgumentException $e) {
    $threw = true;
}
check('zero amount rejected', $threw);

// Client-facing action matrix mirrors escrow_jobs.php ownership rules.
check('pro starts work', escrow_actions_for('FUNDS_HELD_IN_POOL', 'MASTER') === ['WORK_IN_PROGRESS']);
check('pro cannot release', escrow_actions_for('WORK_IN_PROGRESS', 'MASTER') === []);
check('customer releases or disputes', escrow_actions_for('WORK_IN_PROGRESS', 'CUSTOMER') === ['CUSTOMER_APPROVED_RELEASED', 'DISPUTED']);
check('customer cannot start work, only dispute (K15)', escrow_actions_for('FUNDS_HELD_IN_POOL', 'CUSTOMER') === ['DISPUTED']);
check('K15: state machine allows dispute before start', str_contains((string)file_get_contents(__DIR__ . '/../../includes/pdo-security-bootstrap.php'), "'FUNDS_HELD_IN_POOL'         => ['WORK_IN_PROGRESS', 'REFUNDED', 'DISPUTED']"));
check('K15: owner may dispute a never-started job', escrow_transition_denied(['customer_id' => 7, 'master_id' => 12], 'CUSTOMER', 7, 'FUNDS_HELD_IN_POOL', 'DISPUTED') === null);
check('K15: pro cannot dispute before start', escrow_transition_denied(['customer_id' => 7, 'master_id' => 12], 'MASTER', 12, 'FUNDS_HELD_IN_POOL', 'DISPUTED') === 'INVALID_TRANSITION');
check('T25: delivery review after 7 days', ESCROW_REVIEW_AFTER_DAYS === 7);
$api = (string)file_get_contents(__DIR__ . '/../../api/escrow_jobs.php');
check('K15: mark_done action exists and sets work_done_at', str_contains($api, "'mark_done'") && str_contains($api, 'work_done_at = UTC_TIMESTAMP()'));
check('K15: release marks escrow_transactions RELEASED_TO_MASTER', str_contains($api, 'RELEASED_TO_MASTER'));
$cron = (string)file_get_contents(__DIR__ . '/../../scripts/escrow-auto-release.php');
check('T25: scheduled reviews cannot release money', str_contains($cron, '--dry-run') && str_contains($cron, 'review_requested_at')
    && !str_contains($cron, 'RELEASED_TO_MASTER') && !str_contains($cron, 'CUSTOMER_APPROVED_RELEASED'));
check('disputed: customer may still release', escrow_actions_for('DISPUTED', 'CUSTOMER') === ['CUSTOMER_APPROVED_RELEASED']);
check('released is final', escrow_actions_for('CUSTOMER_APPROVED_RELEASED', 'ADMIN') === []);
check('no one refunds from the app (panel only)', !in_array('REFUNDED', escrow_actions_for('DISPUTED', 'ADMIN'), true)
    && !in_array('REFUNDED', escrow_actions_for('FUNDS_HELD_IN_POOL', 'ADMIN'), true));
$job = ['customer_id' => 7, 'master_id' => 12];
check('K1: stranger cannot mark paid', escrow_transition_denied($job, 'CUSTOMER', 99, 'PENDING_PAYMENT', 'FUNDS_HELD_IN_POOL') === 'NOT_FROM_APP');
check('K1: even the owner cannot mark paid', escrow_transition_denied($job, 'CUSTOMER', 7, 'PENDING_PAYMENT', 'FUNDS_HELD_IN_POOL') === 'NOT_FROM_APP');
foreach (['FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'DISPUTED'] as $state) {
    check("O9: ADMIN has no moves for $state", escrow_actions_for($state, 'ADMIN') === []);
    foreach ([1, 7, 12] as $actor) {
        check("O9: even an ADMIN party cannot release $state",
            escrow_transition_denied($job, 'ADMIN', $actor, $state, 'CUSTOMER_APPROVED_RELEASED') === 'NOT_FROM_APP');
    }
}
check('K1: app admin cannot mark paid', escrow_transition_denied($job, 'ADMIN', 1, 'PENDING_PAYMENT', 'FUNDS_HELD_IN_POOL') === 'NOT_FROM_APP');
check('K1: no refund from the app', escrow_transition_denied($job, 'MASTER', 12, 'FUNDS_HELD_IN_POOL', 'REFUNDED') === 'NOT_FROM_APP');
check('assigned pro starts work', escrow_transition_denied($job, 'MASTER', 12, 'FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS') === null);
check('other pro cannot start', escrow_transition_denied($job, 'MASTER', 13, 'FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS') === 'NOT_PARTY');
check('owner releases', escrow_transition_denied($job, 'CUSTOMER', 7, 'WORK_IN_PROGRESS', 'CUSTOMER_APPROVED_RELEASED') === null);
check('other customer cannot release', escrow_transition_denied($job, 'CUSTOMER', 8, 'WORK_IN_PROGRESS', 'CUSTOMER_APPROVED_RELEASED') === 'NOT_PARTY');
check('K13: customer who became a pro still releases their job', escrow_transition_denied($job, 'MASTER', 7, 'WORK_IN_PROGRESS', 'CUSTOMER_APPROVED_RELEASED') === null);
check('the job pro cannot release', escrow_transition_denied($job, 'MASTER', 12, 'WORK_IN_PROGRESS', 'CUSTOMER_APPROVED_RELEASED') === 'INVALID_TRANSITION');
check('pro cannot dispute via app', escrow_transition_denied($job, 'MASTER', 12, 'WORK_IN_PROGRESS', 'DISPUTED') === 'INVALID_TRANSITION');

// Dispute center: reason + description (>= 20 chars) are mandatory.
$good = ['reasonCode' => 'DAMAGE', 'description' => 'Duvar delinirken su borusu patladı, mutfak su aldı.'];
check('valid dispute payload', dispute_payload_errors($good) === []);
check('snake_case reason accepted', dispute_payload_errors(['reason_code' => 'OTHER', 'description' => str_repeat('a', 20)]) === []);
check('missing reason rejected', isset(dispute_payload_errors(['description' => str_repeat('a', 25)])['reasonCode']));
check('unknown reason rejected', dispute_payload_errors(['reasonCode' => 'LATE', 'description' => str_repeat('a', 25)])['reasonCode'] === 'Geçersiz itiraz nedeni.');
check('short description rejected', isset(dispute_payload_errors(['reasonCode' => 'DAMAGE', 'description' => 'kısa'])['description']));
check('description counts unicode chars', dispute_payload_errors(['reasonCode' => 'DAMAGE', 'description' => str_repeat('ş', 20)]) === []);
check('whitespace does not count', isset(dispute_payload_errors(['reasonCode' => 'DAMAGE', 'description' => '   ' . str_repeat('a', 19) . '   '])['description']));
check('overlong description rejected', isset(dispute_payload_errors(['reasonCode' => 'DAMAGE', 'description' => str_repeat('a', 2001)])['description']));
check('both errors reported', count(dispute_payload_errors([])) === 2);
check('all reason codes have a label', count(array_unique(array_map('dispute_reason_label', DISPUTE_REASON_CODES))) === count(DISPUTE_REASON_CODES));
check('unknown reason label falls back', dispute_reason_label('X') === 'Diğer');

check('empty reply rejected', dispute_reply_errors('   ') === ['reply' => 'Yanıt boş olamaz.']);
check('reply accepted', dispute_reply_errors('İş teslim edildi, fotoğraflar ekte.') === []);
check('overlong reply rejected', isset(dispute_reply_errors(str_repeat('b', 2001))['reply']));
check('reply only while open', dispute_can_reply('OPEN') && !dispute_can_reply('PRO_REPLIED') && !dispute_can_reply('RESOLVED_PRO'));

check('full release resolves for pro', dispute_status_for_decision('RELEASE_FULL_TO_PRO') === 'RESOLVED_PRO');
check('full refund resolves for customer', dispute_status_for_decision('FULL_REFUND_TO_CUSTOMER') === 'RESOLVED_CUSTOMER');
check('partial resolves as split', dispute_status_for_decision('PARTIAL_SETTLEMENT') === 'RESOLVED_SPLIT');

$case = ['reason_code' => 'DAMAGE', 'description' => 'Boru patladı.', 'status' => 'OPEN', 'pro_reply' => null, 'created_at' => '2026-11-30 10:00:00'];
$tl = dispute_timeline($case, null);
check('timeline has three steps', array_column($tl, 'key') === ['opened', 'pro_reply', 'decision']);
check('opened step done with reason label', $tl[0]['done'] && $tl[0]['body'] === 'Hasar oluştu · Boru patladı.' && $tl[0]['at'] === '2026-11-30 10:00:00');
check('reply pending', !$tl[1]['done'] && $tl[1]['title'] === 'Uzman yanıtı bekleniyor' && $tl[1]['at'] === null);
check('decision pending', !$tl[2]['done'] && $tl[2]['title'] === 'Karar bekleniyor');

$replied = $case + [];
$replied['pro_reply'] = 'Boru zaten çürüktü.';
$replied['replied_at'] = '2026-11-30 12:00:00';
$replied['status'] = 'PRO_REPLIED';
$tl = dispute_timeline($replied, ['final_decision' => 'PARTIAL_SETTLEMENT', 'reason' => 'Her iki taraf da kusurlu.', 'created_at' => '2026-12-01 09:00:00']);
check('reply step done', $tl[1]['done'] && $tl[1]['title'] === 'Uzman yanıtladı' && $tl[1]['body'] === 'Boru zaten çürüktü.' && $tl[1]['at'] === '2026-11-30 12:00:00');
check('decision step done with note', $tl[2]['done'] && str_starts_with($tl[2]['body'], 'Kısmi uzlaşma') && str_ends_with($tl[2]['body'], 'Her iki taraf da kusurlu.') && $tl[2]['at'] === '2026-12-01 09:00:00');

// --- dispute_evidence_quota_for ----------------------------------------------
check('empty evidence gives full per-party quota',
    function_exists('dispute_evidence_quota_for')
    && dispute_evidence_quota_for([], 7) === [
        'myEvidenceCount'   => 0,
        'evidenceMax'       => DISPUTE_EVIDENCE_MAX,
        'evidenceRemaining' => DISPUTE_EVIDENCE_MAX,
        'overLimit'         => false,
    ]);

$custFive = [
    ['id' => 1, 'uploaderUserId' => 7],
    ['id' => 2, 'uploaderUserId' => 7],
    ['id' => 3, 'uploaderUserId' => 7],
    ['id' => 4, 'uploaderUserId' => 7],
    ['id' => 5, 'uploaderUserId' => 7],
];
check('customer reaching 5 is capped',
    function_exists('dispute_evidence_quota_for')
    && dispute_evidence_quota_for($custFive, 7) === [
        'myEvidenceCount'   => 5,
        'evidenceMax'       => 5,
        'evidenceRemaining' => 0,
        'overLimit'         => true,
    ]);
check('pro still has 5 remaining slots when customer exhausted all 5',
    function_exists('dispute_evidence_quota_for')
    && dispute_evidence_quota_for($custFive, 12) === [
        'myEvidenceCount'   => 0,
        'evidenceMax'       => 5,
        'evidenceRemaining' => 5,
        'overLimit'         => false,
    ]);
$mixedRows = array_merge($custFive, [
    ['id' => 6, 'uploader_user_id' => 12],
    ['id' => 7, 'uploader_user_id' => 12],
]);
check('pro with 2 DB rows has 3 remaining even with 7 total job files',
    function_exists('dispute_evidence_quota_for')
    && dispute_evidence_quota_for($mixedRows, 12) === [
        'myEvidenceCount'   => 2,
        'evidenceMax'       => 5,
        'evidenceRemaining' => 3,
        'overLimit'         => false,
    ]);
check('dispute_evidence_limit_error blocks at cap and allows below cap',
    function_exists('dispute_evidence_limit_error')
    && dispute_evidence_limit_error(4) === null
    && (dispute_evidence_limit_error(5)['errorCode'] ?? null) === 'EVIDENCE_LIMIT');

$upSrc = (string)file_get_contents(__DIR__ . '/../../api/upload_document.php');
$ejSrc = (string)file_get_contents(__DIR__ . '/../../api/escrow_jobs.php');
check('upload_document checks authorization before DAMAGE_REPORT queries and uses dispute_evidence_limit_error',
    strpos($upSrc, "log_security_audit('IDOR_DOCUMENT_UPLOAD_BLOCKED'") < strpos($upSrc, 'dispute_evidence_limit_error(')
    && substr_count($upSrc, 'dispute_evidence_limit_error(') === 2);
check('escrow_jobs dispute GET returns per-viewer quota fields and marks mine on evidence',
    str_contains($ejSrc, "'myEvidenceCount'") && str_contains($ejSrc, "'evidenceRemaining'")
    && str_contains($ejSrc, "'evidenceMax'") && str_contains($ejSrc, "'mine'"));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
