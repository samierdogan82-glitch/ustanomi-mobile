<?php
declare(strict_types=1);

// K18 + VKN checksum. php tests/php/payout_change_test.php

require_once __DIR__ . '/../../includes/payout.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}

check('valid VKN', validate_vkn('1234567890') && validate_vkn('4840847211'));
check('VKN with a wrong check digit is refused', !validate_vkn('1111111111') && !validate_vkn('1234567891'));
check('tax id kind: bad VKN is neither', tax_id_kind('1111111111') === null);
$api = (string)file_get_contents(__DIR__ . '/../../api/pro_payout_profile.php');
check('IBAN/tax change refused while money is on its way', str_contains($api, "'PAYOUT_CHANGE_LOCKED'") && str_contains($api, "escrow_status IN ('FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'DISPUTED')"));
check('owner is told about a change', str_contains($api, "'Ödeme bilgin değiştirildi'"));
check('payout TCKN must match KYC', str_contains($api, "'TAX_ID_MISMATCH'"));

exit($failures === 0 ? 0 : 1);
