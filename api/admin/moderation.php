<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/video-upload.php';

admin_endpoint_headers();
$method  = admin_method();
$payload = $method === 'POST' ? read_json_body() : [];
$action  = admin_action($payload);
$pdo     = db();

if ($method === 'GET' && $action === 'list') {
    require_admin_permission('moderation.view');
    $status = (string)($_GET['status'] ?? 'OPEN');
    if (!in_array($status, ['OPEN', 'HIDDEN', 'DELETED', 'WARNED', 'DISMISSED'], true)) {
        $status = 'OPEN';
    }
    $stmt = $pdo->prepare(
        'SELECT r.id, r.target_type, r.target_id, r.target_owner_user_id, r.reason_code, r.details, r.status, r.created_at,
                u.full_name AS reporter_name,
                COALESCE(tp.skill_title, tc.body, ps.caption, dm.message_body, jr.comment) AS target_title, COALESCE(tp.video_filename, ps.media_filename) AS target_video,
                COALESCE(tp.moderation_state, tc.moderation_state, ps.moderation_state, dm.moderation_state, jr.moderation_state) AS target_state
         FROM moderation_reports r
         JOIN users u ON u.id = r.reporter_user_id
         LEFT JOIN talent_posts tp ON r.target_type = "TALENT_POST" AND tp.id = r.target_id
         LEFT JOIN talent_comments tc ON r.target_type = "COMMENT" AND tc.id = r.target_id
         LEFT JOIN pro_stories ps ON r.target_type = "STORY" AND ps.id = r.target_id
         LEFT JOIN dm_messages dm ON r.target_type = "DM_MESSAGE" AND dm.id = r.target_id
         LEFT JOIN job_reviews jr ON r.target_type = "JOB_REVIEW" AND jr.id = r.target_id
         WHERE r.status = :s ORDER BY r.id ASC LIMIT 200'
    );
    $stmt->execute([':s' => $status]);
    $rows = [];
    foreach ($stmt->fetchAll() as $row) {
        // Hand the reviewer a playable URL instead of the stored file name.
        $row['target_video_url'] = showcase_video_url($row['target_video'] !== null ? (string)$row['target_video'] : null);
        unset($row['target_video']);
        $rows[] = $row;
    }
    json_response(['success' => true, 'rows' => $rows]);
}

if ($method !== 'POST' || $action !== 'act') {
    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}

$admin = require_admin_permission('moderation.act');
require_admin_csrf($admin);
$reason = require_admin_reason($payload, 5);
$reportId = (int)($payload['report_id'] ?? 0);
$decision = (string)($payload['decision'] ?? '');
$statusMap = ['hide' => 'HIDDEN', 'delete' => 'DELETED', 'warn' => 'WARNED', 'dismiss' => 'DISMISSED'];
if (!isset($statusMap[$decision])) {
    json_response(['success' => false, 'error' => 'INVALID_DECISION'], 422);
}

$pdo->beginTransaction();
try {
    $lock = $pdo->prepare('SELECT id, target_type, target_id, target_owner_user_id, status FROM moderation_reports WHERE id = :id FOR UPDATE');
    $lock->execute([':id' => $reportId]);
    $rep = $lock->fetch();
    if (!$rep || $rep['status'] !== 'OPEN') {
        $pdo->rollBack();
        json_response(['success' => false, 'error' => 'REPORT_NOT_OPEN'], 409);
    }
    $files = [];
    require_once __DIR__ . '/../../includes/media-quarantine.php';
    $targetId = (int)$rep['target_id'];
    if ($decision === 'hide' || $decision === 'delete') {
        $state = $decision === 'hide' ? 'HIDDEN' : 'DELETED';
        // Soft delete only: content stays for legal retention, but is no longer shown.
        if ($rep['target_type'] === 'TALENT_POST') {
            $u = $pdo->prepare('UPDATE talent_posts SET moderation_state = :s WHERE id = :id');
            $u->execute([':s' => $state, ':id' => $targetId]);
            $files = post_media_paths($pdo, $targetId);
        } elseif ($rep['target_type'] === 'COMMENT') {
            // Drop the comment from the post's count only on its first removal.
            $u = $pdo->prepare('UPDATE talent_comments SET moderation_state = :s WHERE id = :id AND moderation_state = "VISIBLE"');
            $u->execute([':s' => $state, ':id' => $targetId]);
            if ($u->rowCount() === 1) {
                $pdo->prepare('UPDATE talent_posts p JOIN talent_comments c ON c.talent_post_id = p.id
                               SET p.comments_count = GREATEST(p.comments_count, 1) - 1 WHERE c.id = :id')
                    ->execute([':id' => $targetId]);
            }
        } elseif ($rep['target_type'] === 'STORY') {
            $u = $pdo->prepare('UPDATE pro_stories SET moderation_state = :s WHERE id = :id');
            $u->execute([':s' => $state, ':id' => $targetId]);
            $files = array_filter([story_media_path($pdo, $targetId)]);
        } elseif ($rep['target_type'] === 'DM_MESSAGE') {
            $u = $pdo->prepare('UPDATE dm_messages SET moderation_state = :s WHERE id = :id');
            $u->execute([':s' => $state, ':id' => $targetId]);
        } elseif ($rep['target_type'] === 'JOB_REVIEW') {
            // A hidden review leaves the pro's average at once.
            $u = $pdo->prepare('UPDATE job_reviews SET moderation_state = :s WHERE id = :id');
            $u->execute([':s' => $state, ':id' => $targetId]);
            $pdo->prepare('UPDATE pro_social_profiles p
                           SET p.rating_avg = (SELECT COALESCE(ROUND(AVG(r.stars), 2), 0) FROM job_reviews r
                                               WHERE r.pro_user_id = p.user_id AND r.moderation_state = "VISIBLE"),
                               p.rating_count = (SELECT COUNT(*) FROM job_reviews r
                                                 WHERE r.pro_user_id = p.user_id AND r.moderation_state = "VISIBLE")
                           WHERE p.user_id = (SELECT pro_user_id FROM job_reviews WHERE id = :id)')
                ->execute([':id' => $targetId]);
        } elseif ($rep['target_type'] === 'LIVE_STREAM') {
            $u = $pdo->prepare("UPDATE live_work_streams SET stream_status = 'SUSPENDED', suspended_by_admin_id = :a, suspended_reason = :r WHERE id = :id AND stream_status = 'LIVE'");
            $u->execute([':a' => $admin['id'], ':r' => $reason, ':id' => $targetId]);
        }
    }
    $upd = $pdo->prepare('UPDATE moderation_reports SET status = :s, handled_by_admin_id = :a, handled_at = NOW() WHERE id = :id');
    $upd->execute([':s' => $statusMap[$decision], ':a' => $admin['id'], ':id' => $reportId]);
    admin_audit($admin, 'MODERATION_' . strtoupper($decision), 'MODERATION_REPORT', (string)$reportId,
        ['status' => 'OPEN'], ['status' => $statusMap[$decision], 'target_type' => $rep['target_type'], 'target_id' => $targetId], $reason);
    $pdo->commit();
} catch (Throwable $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    throw $e;
}
// Only move after commit. The HTTP gate already rejects the removed rows.
quarantine_uploads($files);
json_response(['success' => true, 'status' => $statusMap[$decision]]);
