<?php
declare(strict_types=1);

// Run: php tests/php/profile_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/profile.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$ok = validate_profile_update(['fullName' => '  Ayşe   Yılmaz ', 'city' => 'İzmir'], 'CUSTOMER');
check('name whitespace collapsed', $ok['errors'] === [] && $ok['values']['fullName'] === 'Ayşe Yılmaz');
check('city kept', $ok['values']['city'] === 'İzmir');
check('customer ignores pro fields', !isset(validate_profile_update(['fullName' => 'Ali', 'handle' => '@x_y'], 'CUSTOMER')['values']['handle']));

$short = validate_profile_update(['fullName' => 'A'], 'CUSTOMER');
check('name too short', isset($short['errors']['fullName']));
check('name with markup rejected', isset(validate_profile_update(['fullName' => 'Ali <b>'], 'CUSTOMER')['errors']['fullName']));
check('city too long', isset(validate_profile_update(['fullName' => 'Ali Can', 'city' => str_repeat('x', 81)], 'CUSTOMER')['errors']['city']));

$pro = validate_profile_update(['fullName' => 'Mehmet Usta', 'handle' => '@Mehmet.Elektrik', 'professionTitle' => ' Elektrik  Ustası '], 'MASTER');
check('bad handle rejected (dot)', isset($pro['errors']['handle']));
$pro = validate_profile_update(['fullName' => 'Mehmet Usta', 'handle' => '@Mehmet_Elektrik', 'professionTitle' => ' Elektrik  Ustası '], 'MASTER');
check('handle normalised', $pro['errors'] === [] && $pro['values']['handle'] === 'mehmet_elektrik');
check('title whitespace collapsed', $pro['values']['professionTitle'] === 'Elektrik Ustası');
check('empty optional fields are omitted', !isset(validate_profile_update(['fullName' => 'Mehmet Usta'], 'MASTER')['values']['handle']));

$payload = me_user_payload(
    ['id' => 9, 'full_name' => 'Ali & Can', 'role' => 'MASTER', 'is_verified_master' => 1],
    ['phone' => '+905321234567', 'handle' => 'ali_can', 'profession_title' => 'Tesisat', 'city' => 'Bursa']
);
check('payload escapes name', $payload['fullName'] === 'Ali &amp; Can');
check('payload masks phone', $payload['phoneMasked'] === '+90532******67');
check('payload prefixes handle', $payload['handle'] === '@ali_can' && $payload['isVerifiedMaster'] === true);
check('payload without profile', me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'], [])['handle'] === null);
check('short phone fully masked', mask_phone_for_owner('12345') === '*****');

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
