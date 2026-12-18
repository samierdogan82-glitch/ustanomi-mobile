<?php
declare(strict_types=1);

// Run: php tests/php/payout_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/payout.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- IBAN -----------------------------------------------------------------
// Published example IBAN (not a real account).
const GOOD_IBAN = 'TR330006100519786457841326';

check('valid TR iban', validate_turkish_iban(GOOD_IBAN));
check('spaces and lower case are tolerated', validate_turkish_iban('tr33 0006 1005 1978 6457 8413 26'));
check('wrong check digits', !validate_turkish_iban('TR000006100519786457841326'));
check('one digit changed', !validate_turkish_iban('TR330006100519786457841327'));
check('too short', !validate_turkish_iban('TR33000610051978645784132'));
check('too long', !validate_turkish_iban('TR3300061005197864578413260'));
check('foreign iban refused', !validate_turkish_iban('DE89370400440532013000'));
check('letters in body refused', !validate_turkish_iban('TR33000610051978645784132A'));

check('mask keeps TR+check and last 4', mask_iban('TR33 0006 1005 1978 6457 8413 26') === 'TR33******************1326');
check('mask length equals iban length', strlen(mask_iban(GOOD_IBAN)) === 26);
check('mask of a short value is all stars', mask_iban('TR33') === '****');
check('last4', iban_last4(GOOD_IBAN) === '1326');

// --- tax id -----------------------------------------------------------------
check('tckn recognised', tax_id_kind('62601815964') === 'TCKN');
check('tckn with spaces', tax_id_kind('626 018 159 64') === 'TCKN');
check('bad tckn checksum refused', tax_id_kind('10000000147') === null);
check('vkn recognised', tax_id_kind('1234567890') === 'VKN');
check('9 digits refused', tax_id_kind('123456789') === null);
check('12 digits refused', tax_id_kind('123456789012') === null);
check('letters refused', tax_id_kind('12345678a0') === null);
$idKeyB64 = base64_encode(str_repeat("\x51", 32));
$idKey2B64 = base64_encode(str_repeat("\x52", 32));
$prevIdEnv = getenv(IDENTITY_HASH_KEY_ENV);
putenv(IDENTITY_HASH_KEY_ENV);
$missingIdKey = false;
try {
    tax_id_hash('62601815964');
} catch (RuntimeException $e) {
    $missingIdKey = str_contains($e->getMessage(), IDENTITY_HASH_KEY_ENV);
}
check('tax hash fails closed when identity hash key missing', $missingIdKey);
putenv(IDENTITY_HASH_KEY_ENV . '=' . $idKeyB64);
$taxHash1 = tax_id_hash('626 018 159 64');
check('tax hash is keyed HMAC-SHA256 of digits (not raw SHA-256)',
    strlen($taxHash1) === 64
    && $taxHash1 === tax_id_hash('62601815964')
    && $taxHash1 !== hash('sha256', '62601815964')
    && $taxHash1 !== tax_id_hash('62601815964', base64_decode($idKey2B64, true)));
$prevIdEnv === false ? putenv(IDENTITY_HASH_KEY_ENV) : putenv(IDENTITY_HASH_KEY_ENV . '=' . $prevIdEnv);

// --- encryption -------------------------------------------------------------
$keyB64 = base64_encode(str_repeat("\x42", 32));
$key    = payout_encryption_key($keyB64);
check('key decodes to 32 bytes', strlen($key) === 32);

$blob = encrypt_iban(GOOD_IBAN, $key);
check('blob is nonce+tag+ciphertext', strlen($blob) === 12 + 16 + 26);
check('blob fits VARBINARY(255)', strlen($blob) <= 255);
check('blob does not contain the iban', !str_contains($blob, GOOD_IBAN) && !str_contains($blob, '1326'));
check('round trip', decrypt_iban($blob, $key) === GOOD_IBAN);
check('encrypt normalises the iban', decrypt_iban(encrypt_iban('tr33 0006 1005 1978 6457 8413 26', $key), $key) === GOOD_IBAN);
check('fresh nonce per call', encrypt_iban(GOOD_IBAN, $key) !== $blob);

$tampered = $blob;
$tampered[30] = $tampered[30] === 'a' ? 'b' : 'a';
$threw = false;
try {
    decrypt_iban($tampered, $key);
} catch (RuntimeException) {
    $threw = true;
}
check('tampered blob throws', $threw);

$threw = false;
try {
    decrypt_iban($blob, str_repeat("\x01", 32));
} catch (RuntimeException) {
    $threw = true;
}
check('wrong key throws', $threw);

$threw = false;
try {
    decrypt_iban('short', $key);
} catch (RuntimeException) {
    $threw = true;
}
check('truncated blob throws', $threw);

putenv(PAYOUT_KEY_ENV);
$threw = '';
try {
    payout_encryption_key();
} catch (RuntimeException $e) {
    $threw = $e->getMessage();
}
check('missing env key throws a message naming the var', str_contains($threw, PAYOUT_KEY_ENV));

$threw = false;
try {
    payout_encryption_key(base64_encode('too-short'));
} catch (RuntimeException) {
    $threw = true;
}
check('short key refused', $threw);

$threw = false;
try {
    payout_encryption_key('not base64 !!');
} catch (RuntimeException) {
    $threw = true;
}
check('non-base64 key refused', $threw);

putenv(PAYOUT_KEY_ENV . '=' . $keyB64);
check('env key is used when no key is passed', decrypt_iban(encrypt_iban(GOOD_IBAN), $key) === GOOD_IBAN);
putenv(PAYOUT_KEY_ENV);

// --- payload ------------------------------------------------------------------
$good = ['legalName' => '  Mehmet   Usta ', 'taxId' => '626 018 159 64', 'iban' => 'tr33 0006 1005 1978 6457 8413 26'];
$v = validate_payout_payload($good);
check('good payload has no errors', $v['errors'] === []);
check('values normalised', $v['values']['legalName'] === 'Mehmet Usta' && $v['values']['taxId'] === '62601815964'
    && $v['values']['taxIdKind'] === 'TCKN' && $v['values']['iban'] === GOOD_IBAN);
check('vkn payload accepted', validate_payout_payload(['taxId' => '1234567890'] + $good)['values']['taxIdKind'] === 'VKN');
check('short name refused', isset(validate_payout_payload(['legalName' => 'Al'] + $good)['errors']['legalName']));
check('long name refused', isset(validate_payout_payload(['legalName' => str_repeat('a', 151)] + $good)['errors']['legalName']));
check('150 chars accepted', !isset(validate_payout_payload(['legalName' => str_repeat('ş', 150)] + $good)['errors']['legalName']));
check('missing name refused', isset(validate_payout_payload(['taxId' => '1234567890', 'iban' => GOOD_IBAN])['errors']['legalName']));
check('bad tax id refused', isset(validate_payout_payload(['taxId' => '10000000147'] + $good)['errors']['taxId']));
check('bad iban refused', isset(validate_payout_payload(['iban' => 'TR000006100519786457841326'] + $good)['errors']['iban']));
check('empty payload has three errors', count(validate_payout_payload([])['errors']) === 3);
check('errors carry no values for the failed field', !isset(validate_payout_payload(['iban' => 'x'] + $good)['values']['iban']));

// --- row helpers ----------------------------------------------------------------
check('no row is not ready', !payout_ready(null));
check('READY is ready', payout_ready(['status' => 'READY']));
check('ACTIVE is ready', payout_ready(['status' => 'ACTIVE']));
check('DRAFT is not ready', !payout_ready(['status' => 'DRAFT']));
check('PROVIDER_PENDING is not ready', !payout_ready(['status' => 'PROVIDER_PENDING']));
check('REJECTED is not ready', !payout_ready(['status' => 'REJECTED']));

check('first save -> READY', payout_status_after_save(null) === 'READY');
check('provider NONE -> READY', payout_status_after_save(['provider' => 'NONE', 'status' => 'ACTIVE']) === 'READY');
check('provider set -> PROVIDER_PENDING', payout_status_after_save(['provider' => 'IYZICO', 'status' => 'ACTIVE']) === 'PROVIDER_PENDING');

check('legacy key when no row', payout_sub_merchant_key(null, 7) === 'IYZ-SM-7');
check('legacy key when provider NONE', payout_sub_merchant_key(['provider' => 'NONE', 'sub_merchant_key' => 'x'], 7) === 'IYZ-SM-7');
check('legacy key when provider set but key empty', payout_sub_merchant_key(['provider' => 'IYZICO', 'sub_merchant_key' => null], 7) === 'IYZ-SM-7');
check('provider key wins', payout_sub_merchant_key(['provider' => 'IYZICO', 'sub_merchant_key' => 'sm_abc'], 7) === 'sm_abc');

$row = [
    'user_id'        => 7,
    'legal_name'     => 'Mehmet <Usta>',
    'tax_id_hash'    => identity_hash('62601815964', base64_decode($idKeyB64, true)),
    'iban_encrypted' => $blob,
    'iban_masked'    => 'TR33******************1326',
    'iban_last4'     => '1326',
    'provider'       => 'NONE',
    'sub_merchant_key' => null,
    'status'         => 'READY',
    'updated_at'     => '2026-11-30 10:00:00',
];
putenv('USTANOMI_ENV=test');
putenv('USTANOMI_PAYMENT_PROVIDER=fake');
putenv('ALLOW_FAKE_GATEWAY=1');
$p = payout_profile_payload($row);
check('payload is masked only', !isset($p['iban']) && !isset($p['ibanEncrypted']) && !isset($p['taxIdHash']) && !isset($p['taxId']));
check('payload fields', $p['ibanMasked'] === 'TR33******************1326' && $p['ibanLast4'] === '1326'
    && $p['legalName'] === 'Mehmet &lt;Usta&gt;' && $p['status'] === 'READY' && $p['ready'] === true && $p['provider'] === 'NONE');
check('payload never leaks the iban', !str_contains(json_encode($p, JSON_THROW_ON_ERROR), GOOD_IBAN));
check('placeholder for explicit fake testing only', payout_eligible($row, 'IYZ-SM-7'));
putenv('USTANOMI_ENV=production');
putenv('USTANOMI_PAYMENT_PROVIDER=paytr');
putenv('PAYTR_TEST_MODE=0');
putenv('ALLOW_FAKE_GATEWAY=0');
check('no provider blocks real checkout and mobile ready flag', !payout_eligible($row) && !payout_profile_payload($row)['ready']);
$accepted = ['provider' => 'PAYTR', 'status' => 'ACTIVE', 'sub_merchant_key' => 'merchant-7', 'transfer_method' => 'BANK_FILE',
    'provider_acceptance_ref' => 'synthetic-approval', 'provider_accepted_at' => '2020-01-01 12:00:00'] + $row;
check('matching accepted provider and route', payout_eligible($accepted,'merchant-7'));
check('changed offer binding blocks checkout', !payout_eligible($accepted,'old-merchant'));
foreach (['provider' => 'IYZICO', 'status' => 'READY', 'sub_merchant_key' => 'IYZ-SM-7', 'transfer_method' => null,
    'provider_acceptance_ref' => '', 'provider_accepted_at' => null] as $field => $value) {
    check("requires $field", !payout_eligible([$field => $value] + $accepted));
}
check('renewed acceptance changes binding', payout_live_binding($accepted) !== payout_live_binding(['provider_acceptance_ref'=>'new'] + $accepted));
check('no acceptance reference or merchant key in mobile profile', !str_contains(json_encode(payout_profile_payload($accepted)), 'synthetic-approval')
    && !str_contains(json_encode(payout_profile_payload($accepted)), 'merchant-7'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
