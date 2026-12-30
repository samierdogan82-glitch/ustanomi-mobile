<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/feed-stats.php';

/**
 * "Akış & Algoritma": what the feed produced per day and what the ranking
 * currently puts first. Read-only. GET ?action=overview (dashboard.view).
 * Aggregates only: no viewer is identifiable in the answer.
 */
admin_endpoint_headers();
if (admin_method() !== 'GET') {
    json_response(['success' => false, 'error' => 'METHOD_NOT_ALLOWED'], 405);
}
if (admin_action() !== 'overview') {
    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}
require_admin_permission('dashboard.view');
$pdo = db();
json_response([
    'success' => true,
    'summary' => feed_stats_summary($pdo),
    'days'    => feed_stats_days(feed_stats_collect($pdo), gmdate('Y-m-d')),
    'top'     => feed_stats_top_posts($pdo),
]);
