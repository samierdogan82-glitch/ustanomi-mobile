<?php
declare(strict_types=1);

/**
 * POST JSON — report a showcase video, profile, comment, story, DM or job review to moderation.
 * Body: { targetType: "TALENT_POST" | "PROFILE" | "COMMENT" | "STORY" | "DM_MESSAGE" | "JOB_REVIEW", targetId, reasonCode, details }
 * A DM can only be reported by its recipient; the reported party is the sender.
 * Reports land in moderation_reports and appear in the admin Moderasyon queue.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/content-report.php';
init_secure_session();
header('Cache-Control: private, no-store');

if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Yalnızca POST desteklenir.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
enforce_waf_rate_limit('report_content', 20, 3600);
$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);

try {
    $report = parse_content_report($payload);
} catch (InvalidArgumentException $ex) {
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}

$pdo = db();

// Resolve the owner so admins can see whose content it is, and so nobody reports themselves.
if ($report['target_type'] === 'TALENT_POST') {
    $q = $pdo->prepare('SELECT author_user_id AS owner_id FROM talent_posts WHERE id = :id AND moderation_state = "VISIBLE" LIMIT 1');
} elseif ($report['target_type'] === 'COMMENT') {
    $q = $pdo->prepare('SELECT user_id AS owner_id FROM talent_comments WHERE id = :id AND moderation_state = "VISIBLE" LIMIT 1');
} elseif ($report['target_type'] === 'STORY') {
    $q = $pdo->prepare('SELECT author_user_id AS owner_id FROM pro_stories WHERE id = :id AND moderation_state = "VISIBLE" LIMIT 1');
} elseif ($report['target_type'] === 'JOB_REVIEW') {
    // A review is the customer's content: the reviewer is reported, typically by the pro.
    $q = $pdo->prepare('SELECT reviewer_user_id AS owner_id FROM job_reviews WHERE id = :id AND moderation_state = "VISIBLE" LIMIT 1');
} elseif ($report['target_type'] === 'DM_MESSAGE') {
    $q = $pdo->prepare('SELECT sender_user_id, recipient_user_id FROM dm_messages WHERE id = :id AND moderation_state = "VISIBLE" LIMIT 1');
} else {
    $q = $pdo->prepare('SELECT id AS owner_id FROM users WHERE id = :id LIMIT 1');
}
$q->execute([':id' => $report['target_id']]);
$target = $q->fetch();
// A DM is only reportable by its recipient (owner = sender); others get "not found".
$ownerId = $report['target_type'] === 'DM_MESSAGE'
    ? dm_report_owner_id($target, (int)$user['id'])
    : ($target ? (int)$target['owner_id'] : null);
if ($ownerId === null) {
    json_response(['status' => 'error', 'message' => 'İçerik bulunamadı veya zaten kaldırıldı.'], 404);
}
if ($ownerId === (int)$user['id']) {
    json_response(['status' => 'error', 'message' => 'Kendi içeriğinizi şikâyet edemezsiniz.'], 400);
}

// Serialize the open-check and insertion across separate sessions of the same account.
$pdo->beginTransaction();
try {
    $lock = $pdo->prepare('SELECT id FROM users WHERE id = ? FOR UPDATE');
    $lock->execute([(int)$user['id']]);
    if (!$lock->fetchColumn()) {
        throw new RuntimeException('Missing reporter');
    }
    $dup = $pdo->prepare(
        'SELECT id FROM moderation_reports
         WHERE reporter_user_id = :uid AND target_type = :t AND target_id = :tid AND status = "OPEN" ORDER BY id DESC LIMIT 1 FOR UPDATE'
    );
    $dup->execute([':uid' => $user['id'], ':t' => $report['target_type'], ':tid' => $report['target_id']]);
    if ($existing = $dup->fetch()) {
        $pdo->commit();
        json_response(['status' => 'ok', 'reportId' => (int)$existing['id'], 'duplicate' => true,
            'message' => 'Şikâyetiniz zaten inceleniyor.']);
    }

    $ins = $pdo->prepare(
        'INSERT INTO moderation_reports (reporter_user_id, target_type, target_id, target_owner_user_id, reason_code, details, status, created_at)
         VALUES (:uid, :t, :tid, :owner, :reason, :details, "OPEN", NOW())'
    );
    $ins->execute([
        ':uid'     => $user['id'],
        ':t'       => $report['target_type'],
        ':tid'     => $report['target_id'],
        ':owner'   => $ownerId,
        ':reason'  => $report['reason_code'],
        ':details' => $report['details'],
    ]);
    $reportId = (int)$pdo->lastInsertId();
    $pdo->commit();
} catch (Throwable $error) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    json_response(['status' => 'error', 'message' => 'Bildirim kaydedilemedi. Tekrar dene.'], 503);
}
log_security_audit('CONTENT_REPORTED', $report['target_type'], (string)$report['target_id'],
    ['report_id' => $reportId, 'reason' => $report['reason_code']]);

json_response([
    'status'   => 'ok',
    'reportId' => $reportId,
    'message'  => 'Teşekkürler, şikâyetiniz moderasyon ekibine iletildi.',
], 201);
