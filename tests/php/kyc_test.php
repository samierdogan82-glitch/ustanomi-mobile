<?php
declare(strict_types=1);

// Run: php tests/php/kyc_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/kyc.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// Synthetic numbers that satisfy the official algorithm (not real people).
foreach (['10000000146', '62601815964', '18301661332', '28609139020', '70308246202'] as $valid) {
    check("valid tckn $valid", validate_tckn_checksum($valid));
}
check('spaces are ignored', validate_tckn_checksum('626 018 159 64'));
check('wrong 10th digit', !validate_tckn_checksum('10000000156'));
check('wrong 11th digit', !validate_tckn_checksum('10000000147'));
check('leading zero', !validate_tckn_checksum('01000000146'));
check('too short', !validate_tckn_checksum('1000000014'));
check('too long', !validate_tckn_checksum('100000001460'));
check('letters', !validate_tckn_checksum('1000000014a'));
check('all same digits', !validate_tckn_checksum('11111111111'));

check('mask keeps only last two digits', tckn_masked('62601815964') === '*********64');
$kycIdKey = base64_encode(str_repeat("\x37", 32));
$prevKycIdKey = getenv(IDENTITY_HASH_KEY_ENV);
putenv(IDENTITY_HASH_KEY_ENV);
$missingKycKey = false;
try {
    tckn_hash('62601815964');
} catch (RuntimeException $e) {
    $missingKycKey = str_contains($e->getMessage(), IDENTITY_HASH_KEY_ENV);
}
check('tckn_hash throws when key missing', $missingKycKey);
putenv(IDENTITY_HASH_KEY_ENV . '=' . $kycIdKey);
$kycHash = tckn_hash('626 018 159 64');
check('hash is keyed HMAC-SHA256 of the digits (not raw SHA-256)',
    strlen($kycHash) === 64
    && $kycHash === tckn_hash('62601815964')
    && $kycHash === identity_hash_upgrade(identity_hash_v1('62601815964'))
    && $kycHash !== hash('sha256', '62601815964')
    && $kycHash !== tckn_hash('62601815964', str_repeat("\x38", 32)));
require_once __DIR__ . '/../../includes/payout.php';
check('tckn_hash matches tax_id_hash for same input and key',
    tckn_hash('62601815964') === tax_id_hash('62601815964'));
$prevKycIdKey === false ? putenv(IDENTITY_HASH_KEY_ENV) : putenv(IDENTITY_HASH_KEY_ENV . '=' . $prevKycIdKey);

$good = [
    'fullName'        => '  Mehmet   Usta ',
    'tckn'            => '62601815964',
    'professionTitle' => 'Elektrikçi',
    'city'            => 'İzmir',
    'handle'          => '@Mehmet_Elektrik',
    'documentIds'     => [12, '13', 12],
    'escrowConsent'   => true,
];
$v = validate_become_pro($good);
check('good payload has no errors', $v['errors'] === []);
check('values normalised', $v['values']['fullName'] === 'Mehmet Usta' && $v['values']['handle'] === 'mehmet_elektrik'
    && $v['values']['tckn'] === '62601815964' && $v['values']['city'] === 'İzmir');
check('document ids deduplicated as ints', $v['values']['documentIds'] === [12, 13]);

check('tckn checksum enforced', isset(validate_become_pro(['tckn' => '10000000147'] + $good)['errors']['tckn']));
check('handle required', isset(validate_become_pro(['handle' => ''] + $good)['errors']['handle']));
check('title required', isset(validate_become_pro(['professionTitle' => '  '] + $good)['errors']['professionTitle']));
check('city required', isset(validate_become_pro(['city' => ''] + $good)['errors']['city']));
check('consent must be boolean true', isset(validate_become_pro(['escrowConsent' => 'yes'] + $good)['errors']['escrowConsent'])
    && isset(validate_become_pro(['escrowConsent' => false] + $good)['errors']['escrowConsent']));
check('documents required', isset(validate_become_pro(['documentIds' => []] + $good)['errors']['documentIds'])
    && isset(validate_become_pro(['documentIds' => 'x'] + $good)['errors']['documentIds']));
check('bad document id', isset(validate_become_pro(['documentIds' => [0, 'abc']] + $good)['errors']['documentIds']));
check('too many documents', isset(validate_become_pro(['documentIds' => [1, 2, 3, 4, 5, 6]] + $good)['errors']['documentIds']));
check('name rules reused', isset(validate_become_pro(['fullName' => 'A'] + $good)['errors']['fullName']));

$rows = [
    ['id' => 12, 'uploader_user_id' => 7, 'doc_category' => 'ID_CARD'],
    ['id' => 13, 'uploader_user_id' => 7, 'doc_category' => 'CERTIFICATE'],
];
check('documents ok', kyc_documents_error([12, 13], $rows, 7) === null);
check('foreign document rejected', kyc_documents_error([12, 13], $rows, 8) !== null);
check('missing document rejected', kyc_documents_error([12, 13, 14], $rows, 7) !== null);
check('wrong category rejected', kyc_documents_error([12], [['id' => 12, 'uploader_user_id' => 7, 'doc_category' => 'LEAD_PHOTO']], 7) !== null);
check('id card required', kyc_documents_error([13], [$rows[1]], 7) !== null);
check('slots pick id card + first certificate', kyc_document_slots($rows) === [12, 13]);
check('slots without certificate', kyc_document_slots([$rows[0]]) === [12, null]);

check('status map', kyc_status_for_app(null) === 'NONE' && kyc_status_for_app('PENDING_REVIEW') === 'PENDING_REVIEW'
    && kyc_status_for_app('VERIFIED_ALGORITHMIC') === 'APPROVED' && kyc_status_for_app('NVİ_KPS_VERIFIED') === 'APPROVED'
    && kyc_status_for_app('REJECTED') === 'REJECTED' && kyc_status_for_app('SUSPENDED') === 'REJECTED');

check('customer may apply', can_apply_for_pro(['role' => 'CUSTOMER'], null));
check('rejected pro may re-apply', can_apply_for_pro(['role' => 'MASTER'], 'REJECTED'));
check('pending pro may not', !can_apply_for_pro(['role' => 'MASTER'], 'PENDING_REVIEW'));
check('approved pro may not', !can_apply_for_pro(['role' => 'MASTER'], 'VERIFIED_ALGORITHMIC'));
check('admin may not', !can_apply_for_pro(['role' => 'ADMIN'], null));

$payload = me_user_payload(
    ['id' => 9, 'full_name' => 'Ali', 'role' => 'MASTER', 'is_verified_master' => 0],
    ['handle' => 'ali', 'kyc_status' => 'REJECTED', 'rejection_reason' => 'Belge <okunaksız>']
);
check('payload carries kyc status', $payload['kycStatus'] === 'REJECTED' && $payload['rejectionReason'] === 'Belge &lt;okunaksız&gt;');
check('customer payload is NONE', me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'], [])['kycStatus'] === 'NONE'
    && me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'], [])['rejectionReason'] === null);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
