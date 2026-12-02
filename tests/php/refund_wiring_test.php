<?php
declare(strict_types=1);

// Run: php tests/php/refund_wiring_test.php   (exit code 1 on failure)

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- PaymentGateway::refund() wiring: one executor for all money approvals ---
$money = (string)file_get_contents(__DIR__ . '/../../includes/admin-money.php');
check('executor calls the gateway refund', str_contains($money, "->refund(\$providerRef, (int)\$ap['customer_refund_kurus'])"));
check('executor refunds whenever customer_refund_kurus > 0 (full or partial)', str_contains($money, "(int)\$ap['customer_refund_kurus'] > 0 && \$ap['refund_reference'] === null"));
check('executor writes refund_reference', str_contains($money, 'SET refund_reference = :ref'));
check('refund happens after commit (outside the DB transaction)', strpos($money, "SET status = 'EXECUTING'") < strpos($money, '->refund($providerRef'));
$escrow = (string)file_get_contents(__DIR__ . '/../../api/admin/escrow.php');
check('admin/escrow.php executes through it', str_contains($escrow, 'admin_execute_approval($pdo, $admin, $approvalId, $idem, $reason)'));
$disputes = (string)file_get_contents(__DIR__ . '/../../api/admin/disputes.php');
check('admin/disputes.php executes through it', str_contains($disputes, 'admin_execute_approval($pdo, $admin, $approvalId, $idem, $reason)'));
check('admin/disputes.php no longer refunds directly', !str_contains($disputes, '->refund('));

// --- escrow_transactions.refund_reference exists in both the migration and schema.sql ---
$migration = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_11_30_escrow_refund_reference.sql');
check('migration exists', $migration !== '');
check('migration adds refund_reference to escrow_transactions',
    str_contains($migration, 'ALTER TABLE escrow_transactions') && str_contains($migration, 'refund_reference'));

$schema = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
check('schema.sql exists', $schema !== '');
check('schema.sql declares refund_reference on escrow_transactions',
    (bool)preg_match('/CREATE TABLE IF NOT EXISTS escrow_transactions \(.*?refund_reference VARCHAR/s', $schema));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
