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

// --- PaymentGateway::refund() wiring (docs/ROADMAP.md:728) ---
$escrow = (string)file_get_contents(__DIR__ . '/../../api/admin/escrow.php');
check('admin/escrow.php exists', $escrow !== '');
check('admin/escrow.php calls the gateway refund', str_contains($escrow, '->refund('));
check('admin/escrow.php writes refund_reference', str_contains($escrow, 'refund_reference'));
check('admin/escrow.php only refunds the REFUNDED target', str_contains($escrow, "if (\$target === 'REFUNDED')"));

$disputes = (string)file_get_contents(__DIR__ . '/../../api/admin/disputes.php');
check('admin/disputes.php exists', $disputes !== '');
check('admin/disputes.php calls the gateway refund', str_contains($disputes, '->refund('));
check('admin/disputes.php writes refund_reference', str_contains($disputes, 'refund_reference'));
check('admin/disputes.php refunds whenever customer_refund_kurus > 0 (full or partial)',
    str_contains($disputes, 'if ($refund > 0)'));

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
