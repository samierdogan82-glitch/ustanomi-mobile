<?php

declare(strict_types=1);

// Run: php tests/php/checkout_agreement_test.php   (exit code 1 on failure)
// The per-checkout copy of what the customer agreed to, and the receipt.

require_once __DIR__ . '/../../includes/consent.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$lead  = ['id' => 10, 'service_title' => 'Sigorta panosu', 'category' => 'Elektrik', 'city' => 'İstanbul', 'details' => str_repeat('a', 900)];
$offer = ['id' => 100, 'pro_user_id' => 2, 'pro_display_name' => 'Mehmet Usta', 'estimated_duration' => '1 gün',
    'warranty_label' => '12 Ay', 'proposal_note' => 'Malzeme dahil.'];
$split = ['commission' => 19800, 'master' => 145200];
$snap  = checkout_agreement_snapshot($lead, $offer, 7, 'Ayşe K.', 165000, $split, '2026-11-29', '2026-12-02 10:00:00');

check('parties, service and offer are kept', $snap['customer'] === ['userId' => 7, 'name' => 'Ayşe K.']
    && $snap['pro'] === ['userId' => 2, 'name' => 'Mehmet Usta'] && $snap['service']['leadId'] === 10 && $snap['offer']['offerId'] === 100);
check('price split adds up to the total (kuruş)', $snap['price']['proShareKurus'] + $snap['price']['platformFeeKurus'] === $snap['price']['totalKurus']);
check('both checkout documents and the terms version are named', $snap['documents'] === USTANOMI_CHECKOUT_CONSENT_DOCS && $snap['termsVersion'] === '2026-11-29');
check('the cancellation terms shown on the sheet are kept', $snap['terms'] === USTANOMI_CHECKOUT_TERMS_TEXT && str_contains($snap['terms'], 'iade'));
$sheet = (string)file_get_contents(__DIR__ . '/../../flutter_app/lib/features/requests/offers_screen.dart');
check('checkout text matches the saved snapshot', str_contains((string)preg_replace("/'\\s*'/", '', $sheet), USTANOMI_CHECKOUT_TERMS_TEXT));
check('long free text is capped', mb_strlen($snap['service']['details']) === 500);

$h = checkout_agreement_hash($snap);
check('hash is SHA-256 hex', preg_match('/^[0-9a-f]{64}$/', $h) === 1);
check('same snapshot, same hash', $h === checkout_agreement_hash(checkout_agreement_snapshot($lead, $offer, 7, 'Ayşe K.', 165000, $split, '2026-11-29', '2026-12-02 10:00:00')));
$edited = $snap;
$edited['price']['totalKurus'] = 100;
check('any edit changes the hash', $h !== checkout_agreement_hash($edited));

if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->exec('CREATE TABLE checkout_agreements (service_request_id INT PRIMARY KEY, customer_user_id INT, pro_user_id INT, lead_id INT,
        offer_id INT, terms_version TEXT, snapshot_json TEXT, snapshot_sha256 TEXT, accepted_at TEXT, ip TEXT)');
    record_checkout_agreement($pdo, 55, 10, $snap, '203.0.113.9');
    $row = $pdo->query('SELECT * FROM checkout_agreements WHERE service_request_id = 55')->fetch(PDO::FETCH_ASSOC);
    check('stored with parties, offer and version', (int)$row['customer_user_id'] === 7 && (int)$row['pro_user_id'] === 2
        && (int)$row['offer_id'] === 100 && $row['terms_version'] === '2026-11-29');
    check('stored JSON matches its stored hash', hash('sha256', $row['snapshot_json']) === $row['snapshot_sha256'] && $row['snapshot_sha256'] === $h);
    $threw = false;
    try {
        record_checkout_agreement($pdo, 55, 10, $snap, '203.0.113.9');
    } catch (PDOException) {
        $threw = true;
    }
    check('one copy per job (a second insert is refused)', $threw);
} else {
    echo "SKIPPED: pdo_sqlite not loaded (agreement storage)\n";
}

// Wiring
$co = (string)file_get_contents(__DIR__ . '/../../api/checkout.php');
$consentAt = strpos($co, 'record_checkout_consent($pdo');
$agreeAt = strpos($co, 'record_checkout_agreement($pdo, $jobId, $leadId');
check('checkout stores the copy right after the consents, in the same transaction', $consentAt !== false && $agreeAt !== false
    && $agreeAt > $consentAt && strpos($co, '$pdo->commit();', (int)$agreeAt) !== false
    && !str_contains(substr($co, (int)$consentAt, (int)$agreeAt - (int)$consentAt), '$pdo->commit();'));
check('the copy uses the server-side price and split', str_contains(substr($co, (int)$agreeAt, 400), '$totalKurus, $split'));
$jobs = (string)file_get_contents(__DIR__ . '/../../api/escrow_jobs.php');
$rc = substr($jobs, (int)strpos($jobs, "=== 'receipt'"), 2600);
check('receipt only for a party of the job', str_contains($rc, 'dispute_job_for($pdo, $user, $requestId)') && str_contains($rc, '403'));
check('no receipt without a completed payment', str_contains($rc, "status NOT IN ('PENDING', 'FAILED')") && str_contains($rc, "'NOT_PAID'"));
check('receipt returns the stored copy and its hash', str_contains($rc, 'FROM checkout_agreements') && str_contains($rc, "'sha256'"));

echo $failures === 0 ? "\nALL PASS\n" : "\n$failures FAILURE(S)\n";
exit($failures === 0 ? 0 : 1);
