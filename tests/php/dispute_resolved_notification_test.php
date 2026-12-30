<?php
declare(strict_types=1);

// A dispute decision can be executed from two admin endpoints (escrow.php
// "approve" and disputes.php "approve_decision"); both sides of the job must
// hear about it either way. php tests/php/dispute_resolved_notification_test.php

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/notifications.php';
require_once __DIR__ . '/../../includes/admin-money.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}

function resolved_db(): PDO
{
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('CREATE TABLE users (id INTEGER PRIMARY KEY, notif_muted TEXT)');
    $pdo->exec('CREATE TABLE service_requests (id INTEGER PRIMARY KEY, customer_id INT, master_id INT, title TEXT)');
    $pdo->exec('CREATE TABLE admin_dual_approvals (id INTEGER PRIMARY KEY, action_type TEXT, status TEXT, service_request_id INT)');
    $pdo->exec('CREATE TABLE escrow_dispute_decisions (id INTEGER PRIMARY KEY, service_request_id INT, final_decision TEXT,
        customer_refund_kurus INT, pro_payout_kurus INT)');
    $pdo->exec("CREATE TABLE user_notifications (id INTEGER PRIMARY KEY, user_id INT, notif_type TEXT, title TEXT, body TEXT,
        deep_link TEXT, sms_state TEXT, is_read INT DEFAULT 0)");
    // notify_user() also queues a push when the user has a device; nobody has one here.
    $pdo->exec('CREATE TABLE device_push_tokens (id INTEGER PRIMARY KEY, user_id INT, platform TEXT, token TEXT UNIQUE)');
    $pdo->exec("CREATE TABLE push_outbox (id INTEGER PRIMARY KEY, notification_id INT, user_id INT, status TEXT DEFAULT 'PENDING',
        next_attempt_at TEXT, created_at TEXT)");
    $pdo->exec('INSERT INTO users (id) VALUES (10), (20), (30)');
    return $pdo;
}

/** @return list<array<string,mixed>> */
function resolved_rows(PDO $pdo): array
{
    return $pdo->query('SELECT user_id, body, deep_link FROM user_notifications ORDER BY user_id')->fetchAll();
}

check('the shared notifier exists', function_exists('admin_notify_dispute_resolved'));
if (!function_exists('admin_notify_dispute_resolved')) {
    echo "\n1 check(s) failed; the rest need the function.\n";
    exit(1);
}

// 1. An executed dispute decision: customer and pro each get one notification.
$pdo = resolved_db();
$pdo->exec("INSERT INTO service_requests VALUES (7, 10, 20, 'Banyo tadilatı')");
$pdo->exec("INSERT INTO admin_dual_approvals VALUES (1, 'DISPUTE_DECISION', 'EXECUTED', 7)");
$pdo->exec("INSERT INTO escrow_dispute_decisions (service_request_id, final_decision, customer_refund_kurus, pro_payout_kurus)
    VALUES (7, 'PARTIAL_SETTLEMENT', 40000, 52800)");
check('executed dispute decision is announced', admin_notify_dispute_resolved($pdo, 1) === true);
$rows = resolved_rows($pdo);
check('customer and pro are both told, once each', array_column($rows, 'user_id') === [10, 20]);
check('the partial split is in the text', count($rows) === 2 && str_contains((string)$rows[0]['body'], '528,00') && str_contains((string)$rows[0]['body'], '400,00'));
check('the link opens the dispute of that job', count($rows) === 2 && $rows[0]['deep_link'] === '/jobs/7/dispute');

// 2. A manual escrow refund is not a dispute decision: nothing is sent.
$pdo = resolved_db();
$pdo->exec("INSERT INTO service_requests VALUES (8, 10, 20, 'Boya')");
$pdo->exec("INSERT INTO admin_dual_approvals VALUES (2, 'ESCROW_REFUND', 'EXECUTED', 8)");
check('manual refund sends no dispute notification', admin_notify_dispute_resolved($pdo, 2) === false && resolved_rows($pdo) === []);

// 3. A decision that has not been executed yet: nothing is sent.
$pdo = resolved_db();
$pdo->exec("INSERT INTO service_requests VALUES (9, 10, 20, 'Elektrik')");
$pdo->exec("INSERT INTO admin_dual_approvals VALUES (3, 'DISPUTE_DECISION', 'PENDING', 9)");
check('pending decision sends nothing', admin_notify_dispute_resolved($pdo, 3) === false && resolved_rows($pdo) === []);

// 4. A job without an assigned pro: only the customer is told.
$pdo = resolved_db();
$pdo->exec("INSERT INTO service_requests VALUES (11, 30, NULL, 'Tesisat')");
$pdo->exec("INSERT INTO admin_dual_approvals VALUES (4, 'DISPUTE_DECISION', 'EXECUTED', 11)");
$pdo->exec("INSERT INTO escrow_dispute_decisions (service_request_id, final_decision, customer_refund_kurus, pro_payout_kurus)
    VALUES (11, 'FULL_REFUND_TO_CUSTOMER', 100000, 0)");
check('no pro on the job: customer only', admin_notify_dispute_resolved($pdo, 4) === true && array_column(resolved_rows($pdo), 'user_id') === [30]);

// 5. Unknown approval id.
check('unknown approval sends nothing', admin_notify_dispute_resolved(resolved_db(), 999) === false);

// 6. Both endpoints that can execute a decision call the notifier after the money moved.
$escrow = (string)file_get_contents(__DIR__ . '/../../api/admin/escrow.php');
$disp   = (string)file_get_contents(__DIR__ . '/../../api/admin/disputes.php');
foreach (['escrow.php' => $escrow, 'disputes.php' => $disp] as $name => $src) {
    $exec   = strpos($src, 'admin_execute_approval($pdo, $admin, $approvalId, $idem, $reason);');
    $notify = strpos($src, 'admin_notify_dispute_resolved($pdo, $approvalId);');
    check($name . ' notifies after executing', $exec !== false && $notify !== false && $notify > $exec);
}
check('disputes.php has no second copy of the notification', !str_contains($disp, "'JOB_RESOLVED'"));

echo "\n" . ($failures === 0 ? 'ALL PASS' : $failures . ' check(s) failed') . "\n";
exit($failures === 0 ? 0 : 1);
