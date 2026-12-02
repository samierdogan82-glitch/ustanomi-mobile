<?php
declare(strict_types=1);

/**
 * Cron (every 15 minutes): closes 3DS payments the customer abandoned.
 * PayTR sends no callback when the payment page is simply left, so such a job
 * would keep its lead locked at OFFER_ACCEPTED forever. After
 * PAYMENT_PENDING_GRACE_S (2 h; PayTR's page closes after 30 min) the escrow
 * row becomes EXPIRED, the job PAYMENT_FAILED and the lead reopens, exactly
 * like a "failed" callback. A success callback that still comes later is kept
 * as LATE_PAID for an admin refund (includes/payments/paytr_callback.php).
 *   php scripts/expire-pending-payments.php [--dry-run]
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/escrow-jobs.php';
require_once __DIR__ . '/../includes/payments/paytr_callback.php';

$dry = in_array('--dry-run', $argv, true);
$closed = expire_stale_pending_payments(db(), time(), PAYMENT_PENDING_GRACE_S, $dry);
foreach ($closed as $jobId) {
    if ($dry) {
        echo "would expire job $jobId\n";
    } else {
        log_security_audit('PAYMENT_PENDING_EXPIRED', 'SERVICE_REQUEST', (string)$jobId);
    }
}
if ($closed !== []) {
    echo gmdate('c') . ' ' . ($dry ? 'would expire ' : 'expired ') . count($closed) . "\n";
}
