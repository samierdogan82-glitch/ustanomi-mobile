<?php
declare(strict_types=1);

// K9/K10: four-eyes money approvals. php tests/php/admin_money_test.php

require_once __DIR__ . '/../../includes/escrow-jobs.php';
// can_transition_escrow lives in the bootstrap; admin-money needs the admin helpers only for execution.
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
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

$ap = ['action_type' => 'DISPUTE_DECISION', 'dispute_final_decision' => 'PARTIAL_SETTLEMENT', 'requested_by_admin_id' => 1,
       'amount_kurus' => 100000, 'pro_net_kurus' => 52800, 'platform_fee_kurus' => 7200, 'customer_refund_kurus' => 40000];
$disputed = ['escrow_status' => 'DISPUTED', 'agreed_amount_cents' => 100000];
check('requester cannot execute their own proposal', admin_approval_check($ap, $disputed, 1) === 'FOUR_EYES_REQUIRED');
check('a second admin can', admin_approval_check($ap, $disputed, 2) === null);
check('partial settlement releases to the pro', admin_approval_target($ap) === 'CUSTOMER_APPROVED_RELEASED');
check('full refund target', admin_approval_target(['dispute_final_decision' => 'FULL_REFUND_TO_CUSTOMER'] + $ap) === 'REFUNDED');
check('dispute decision needs an open dispute', admin_approval_check($ap, ['escrow_status' => 'CUSTOMER_APPROVED_RELEASED'] + $disputed, 2) === 'DISPUTE_NOT_OPEN');
check('kuruş must add up', admin_approval_check(['customer_refund_kurus' => 39999] + $ap, $disputed, 2) === 'KURUS_CONSERVATION_VIOLATION');
check('amount changed since the request', admin_approval_check($ap, ['agreed_amount_cents' => 90000] + $disputed, 2) === 'AMOUNT_CHANGED');
$rel = ['action_type' => 'ESCROW_RELEASE', 'dispute_final_decision' => null, 'pro_net_kurus' => 88000, 'platform_fee_kurus' => 12000, 'customer_refund_kurus' => 0] + $ap;
check('manual release of a disputed job is refused', admin_approval_check($rel, $disputed, 2) === 'USE_DISPUTE_CENTER');
check('manual release from work in progress is fine', admin_approval_check($rel, ['escrow_status' => 'WORK_IN_PROGRESS'] + $disputed, 2) === null);

$mig = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_15_admin_money_safety.sql');
check('one open approval per job (checked under the row lock)', substr_count((string)file_get_contents(__DIR__ . '/../../api/admin/escrow.php') . $disp = (string)file_get_contents(__DIR__ . '/../../api/admin/disputes.php'), 'admin_job_has_open_approval($pdo, $requestId)') === 2);
$disp = (string)file_get_contents(__DIR__ . '/../../api/admin/disputes.php');
check('decide only proposes (PENDING), nothing moves', str_contains($disp, "'approval_id' => \$approvalId, 'status' => 'PENDING'") && !str_contains($disp, 'UPDATE service_requests'));
$sec = (string)file_get_contents(__DIR__ . '/../../includes/admin-security.php');
check('self-dealing audit survives the rollback', strpos($sec, '$pdo->rollBack();') < strpos($sec, "admin_audit(\$admin, 'SELF_DEALING_BLOCKED'"));

// Dispute center: the panel sees the case, the job's own rate and open approvals;
// evidence files are served to disputes.view only, checked and audited.
$list = substr($disp, (int)strpos($disp, "\$action === 'list'"), 2500);
check('dispute list joins the case and reports the job rate', str_contains($list, 'LEFT JOIN dispute_cases c') && str_contains($list, "'fee_bps'      => \$feeBps"));
check('dispute list flags an open four-eyes approval', str_contains($list, "a.action_type = 'DISPUTE_DECISION' AND a.status = 'PENDING'") && str_contains($list, "'open_approval_id'"));
$docEp = substr($disp, (int)strpos($disp, "\$action === 'document'"), 2200);
check('evidence viewer needs disputes.view', str_contains($docEp, "require_admin_permission('disputes.view')"));
check('evidence viewer only serves files of a disputed job', str_contains($docEp, "r.escrow_status = 'DISPUTED'") && str_contains($docEp, 'FROM dispute_cases c'));
check('evidence viewer re-validates the stored name', str_contains($docEp, "'/^[a-f0-9]{32}\\.(jpg|png|webp|pdf)$/'"));
check('evidence views are audited, never cached', str_contains($docEp, "'DISPUTE_DOCUMENT_VIEWED'") && str_contains($docEp, 'Cache-Control: no-store') && str_contains($docEp, 'nosniff'));

exit($failures === 0 ? 0 : 1);
