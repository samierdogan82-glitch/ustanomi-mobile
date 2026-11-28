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
check('customer cannot start work', escrow_actions_for('FUNDS_HELD_IN_POOL', 'CUSTOMER') === []);
check('disputed: customer may still release', escrow_actions_for('DISPUTED', 'CUSTOMER') === ['CUSTOMER_APPROVED_RELEASED']);
check('released is final', escrow_actions_for('CUSTOMER_APPROVED_RELEASED', 'ADMIN') === []);
check('admin may refund a dispute', in_array('REFUNDED', escrow_actions_for('DISPUTED', 'ADMIN'), true));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
