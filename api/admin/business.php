<?php
declare(strict_types=1);

/**
 * Admin: business profiles (includes/business_review.php).
 * GET  ?action=list&q=&status=&page=        business.view
 * GET  ?action=detail&id=<user_id>          business.view (row + public view + decision history)
 * POST {action: decide, id, decision, version, reason}          business.decide + X-Admin-CSRF
 * POST {action: update, id, version, reason, legal_name, brand_mark, categories[], service_area, website_url}
 * The state only ever changes through the decision table; the client never
 * sends a status or a "verified" flag.
 */

require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/business_review.php';

admin_endpoint_headers();
$method  = admin_method();
$payload = $method === 'POST' ? read_json_body() : [];
$action  = admin_action($payload);
$pdo     = db();

const BUSINESS_PAGE_SIZE = 25;

if ($method === 'GET' && $action === 'list') {
    require_admin_permission('business.view');
    $status = (string)($_GET['status'] ?? '');
    $q      = trim(mb_substr((string)($_GET['q'] ?? ''), 0, 80));
    $page   = max(1, min(1000, (int)($_GET['page'] ?? 1)));
    $where  = [];
    $params = [];
    if ($status !== '') {
        if (!in_array($status, USTANOMI_BUSINESS_STATUSES, true)) {
            json_response(['success' => false, 'error' => 'INVALID_STATUS'], 422);
        }
        $where[] = 'b.review_status = :st';
        $params[':st'] = $status;
    }
    if ($q !== '') {
        // LIKE wildcards in the search text are literal.
        $like = '%' . addcslashes($q, '%_\\') . '%';
        $where[] = '(b.legal_name LIKE :q1 OR b.brand_mark LIKE :q2 OR u.full_name LIKE :q3 OR p.handle LIKE :q4'
            . (ctype_digit($q) ? ' OR b.user_id = :qid' : '') . ')';
        $params += [':q1' => $like, ':q2' => $like, ':q3' => $like, ':q4' => $like];
        if (ctype_digit($q)) {
            $params[':qid'] = (int)$q;
        }
    }
    $sqlWhere = $where ? ' WHERE ' . implode(' AND ', $where) : '';
    $count = $pdo->prepare('SELECT COUNT(*) FROM ' . BUSINESS_ADMIN_FROM . $sqlWhere);
    $count->execute($params);
    $total = (int)$count->fetchColumn();
    $stmt = $pdo->prepare('SELECT ' . BUSINESS_ADMIN_COLUMNS . ' FROM ' . BUSINESS_ADMIN_FROM . $sqlWhere
        . ' ORDER BY FIELD(b.review_status, "PENDING", "NEEDS_INFO", "VERIFIED", "DISABLED", "REJECTED"), b.updated_at DESC'
        . ' LIMIT ' . BUSINESS_PAGE_SIZE . ' OFFSET ' . (($page - 1) * BUSINESS_PAGE_SIZE));
    $stmt->execute($params);
    json_response([
        'success'   => true,
        'rows'      => array_map('business_admin_row', $stmt->fetchAll()),
        'total'     => $total,
        'page'      => $page,
        'page_size' => BUSINESS_PAGE_SIZE,
        'category_labels' => array_map(static fn(array $c): string => $c[0], USTANOMI_BUSINESS_CATEGORIES),
    ]);
}

if ($method === 'GET' && $action === 'detail') {
    require_admin_permission('business.view');
    $id = (int)($_GET['id'] ?? 0);
    $stmt = $pdo->prepare('SELECT ' . BUSINESS_ADMIN_COLUMNS . ' FROM ' . BUSINESS_ADMIN_FROM . ' WHERE b.user_id = :id');
    $stmt->execute([':id' => $id]);
    $row = $stmt->fetch();
    if (!$row) {
        json_response(['success' => false, 'error' => 'BUSINESS_NOT_FOUND'], 404);
    }
    // This profile's own decision history from the hash-chained audit log.
    $h = $pdo->prepare('SELECT l.id, l.action, l.admin_role, l.before_json, l.after_json, l.reason, l.created_at,
            a.full_name AS admin_name
        FROM admin_audit_log l LEFT JOIN admin_users a ON a.id = l.admin_user_id
        WHERE l.target_type = "BUSINESS_PROFILE" AND l.target_id = :t ORDER BY l.id DESC LIMIT 100');
    $h->execute([':t' => (string)$id]);
    $history = [];
    foreach ($h->fetchAll() as $r) {
        $history[] = [
            'id'         => (int)$r['id'],
            'action'     => (string)$r['action'],
            'admin_name' => $r['admin_name'] !== null ? (string)$r['admin_name'] : null,
            'admin_role' => (string)$r['admin_role'],
            'before'     => json_decode((string)($r['before_json'] ?? 'null'), true),
            'after'      => json_decode((string)($r['after_json'] ?? 'null'), true),
            'reason'     => (string)$r['reason'],
            'created_at' => (string)$r['created_at'],
        ];
    }
    json_response([
        'success'     => true,
        'row'         => business_admin_row($row),
        // Exactly what the app's profile API (social.php) shows now; null = hidden.
        'public_view' => business_profile_for($pdo, $id),
        'history'     => $history,
        'categories'  => array_map(static fn(array $c): string => $c[0], USTANOMI_BUSINESS_CATEGORIES),
    ]);
}

if ($method !== 'POST' || !in_array($action, ['decide', 'update'], true)) {
    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}

$admin = require_admin_permission('business.decide');
require_admin_csrf($admin);
$id = filter_var($payload['id'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
$version = filter_var($payload['version'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
if ($id === false || $id === null) {
    json_response(['success' => false, 'error' => 'INVALID_INPUT', 'field' => 'id'], 422);
}
if ($version === false || $version === null) {
    json_response(['success' => false, 'error' => 'INVALID_INPUT', 'field' => 'version'], 422);
}

try {
    if ($action === 'decide') {
        $decision = (string)($payload['decision'] ?? '');
        $out = business_apply_decision($pdo, $admin, (int)$id, $decision, (int)$version, (string)($payload['reason'] ?? ''));
    } else {
        $out = business_apply_update($pdo, $admin, (int)$id, (int)$version, $payload, (string)($payload['reason'] ?? ''));
    }
} catch (BusinessReviewError $e) {
    $messages = [
        'INVALID_DECISION'   => 'Geçersiz karar.',
        'INVALID_TRANSITION' => 'Bu durumdan bu karara geçilemez.',
        'REASON_REQUIRED'    => 'En az 10 karakterlik açıklama zorunludur.',
        'BUSINESS_NOT_FOUND' => 'İşletme profili bulunamadı.',
        'STALE'              => 'Kayıt siz bakarken değişti; güncel hâli yüklendi, lütfen tekrar inceleyin.',
        'INVALID_INPUT'      => 'Girdi geçersiz.',
    ];
    json_response(['success' => false, 'error' => $e->errorCode, 'message' => (string)($e->extra['message'] ?? $messages[$e->errorCode] ?? $e->errorCode)] + $e->extra, $e->status);
}
json_response(['success' => true] + $out);
