<?php

declare(strict_types=1);

// Run: php tests/php/offer_trust_test.php   (exit code 1 on failure)
// Offers carry what a customer compares; jobs and leads carry their context.

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$offers = (string)file_get_contents(__DIR__ . '/../../api/pro_offers.php');
check('both per-lead offer queries add the pro trust columns', substr_count($offers, "' . OFFER_PRO_TRUST_COLUMNS . '") === 2);
check('trust: handle, rating, verification, finished jobs', str_contains($offers, 'AS pro_handle') && str_contains($offers, 'AS pro_rating')
    && str_contains($offers, 'AS pro_verified') && str_contains($offers, 'AS pro_completed_jobs'));
check('finished jobs count only released ones', str_contains($offers, 'sr.escrow_status = "CUSTOMER_APPROVED_RELEASED"'));
check('every offer row gets the trust fields', str_contains($offers, '] + offer_pro_trust($row);'));
$leads = (string)file_get_contents(__DIR__ . '/../../api/leads.php');
check('leads report live offers (pending or accepted)', str_contains($leads, 'po.state IN ("PENDING", "ACCEPTED")) AS offers_count')
    && str_contains($leads, "'offersCount'"));
$jobs = (string)file_get_contents(__DIR__ . '/../../api/escrow_jobs.php');
check('jobs name the other party', str_contains($jobs, 'AS pro_name') && str_contains($jobs, 'AS customer_name') && str_contains($jobs, "'pro_handle'"));

echo $failures === 0 ? "\nALL PASS\n" : "\n$failures FAILURE(S)\n";
exit($failures === 0 ? 0 : 1);
