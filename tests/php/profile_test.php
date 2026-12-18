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
$cu = validate_profile_update(['fullName' => 'Ali', 'handle' => '@X_y', 'professionTitle' => 'Tesisat'], 'CUSTOMER')['values'];
check('customer may pick a handle, pro fields ignored', ($cu['handle'] ?? null) === 'x_y' && !isset($cu['professionTitle']));

$short = validate_profile_update(['fullName' => 'A'], 'CUSTOMER');
check('name too short', isset($short['errors']['fullName']));
check('name with markup rejected', isset(validate_profile_update(['fullName' => 'Ali <b>'], 'CUSTOMER')['errors']['fullName']));
check('city too long', isset(validate_profile_update(['fullName' => 'Ali Can', 'city' => str_repeat('x', 81)], 'CUSTOMER')['errors']['city']));

$pro = validate_profile_update(['fullName' => 'Mehmet Usta', 'handle' => '@Mehmet.Elektrik', 'professionTitle' => 'Elektrik'], 'MASTER');
check('bad handle rejected (dot)', isset($pro['errors']['handle']));
$pro = validate_profile_update(['fullName' => 'Mehmet Usta', 'handle' => '@Mehmet_Elektrik', 'professionTitle' => ' Elektrik '], 'MASTER');
check('handle normalised', $pro['errors'] === [] && $pro['values']['handle'] === 'mehmet_elektrik');
check('title trimmed', $pro['values']['professionTitle'] === 'Elektrik');
check('unknown custom title rejected', isset(validate_profile_update(['fullName' => 'Mehmet Usta', 'professionTitle' => 'Uzman'], 'MASTER')['errors']['professionTitle']));
check('amp normalized in professionTitle', validate_profile_update(['fullName' => 'Mehmet Usta', 'professionTitle' => 'Klima &amp; İklimlendirme'], 'MASTER')['values']['professionTitle'] === 'Klima & İklimlendirme');
$pMatched = me_user_payload(['id' => 1, 'full_name' => 'A', 'role' => 'MASTER'], ['profession_title' => 'Özel Mobilya & İç Mimari']);
$pLegacy  = me_user_payload(['id' => 2, 'full_name' => 'B', 'role' => 'MASTER'], ['profession_title' => '<b>Serbest</b>']);
check('R-6 catalog professionTitle stays unescaped and legacy free-text is escaped',
    $pMatched['professionTitle'] === 'Özel Mobilya & İç Mimari'
    && $pMatched['professionMatched'] === true
    && $pLegacy['professionTitle'] === '&lt;b&gt;Serbest&lt;/b&gt;'
    && $pLegacy['professionMatched'] === false);
check('Mobilya Montaj kept distinct from Özel Mobilya & İç Mimari', service_category('Mobilya Montaj') === 'Mobilya Montaj'
    && service_category('Mobilya ustası') === 'Özel Mobilya & İç Mimari'
    && service_profession_known('Mobilya Montaj')
    && !service_profession_known('Uydurma Meslek'));
check('WORKSHOP requires workshopAddress when empty sent', isset(validate_profile_update(['fullName' => 'Ali Can', 'workMode' => 'WORKSHOP', 'workshopAddress' => ''], 'MASTER')['errors']['workshopAddress']));
check('empty optional fields are omitted', !isset(validate_profile_update(['fullName' => 'Mehmet Usta'], 'MASTER')['values']['handle']));

// District (ilçe): optional; '' clears, absent leaves, markup/length rejected.
$d = validate_profile_update(['fullName' => 'Ali Can', 'city' => 'İstanbul', 'district' => ' Kadıköy '], 'MASTER');
check('district trimmed and kept', $d['errors'] === [] && $d['values']['district'] === 'Kadıköy');
check('district absent → not in values', !array_key_exists('district', validate_profile_update(['fullName' => 'Ali Can'], 'MASTER')['values']));
check('district empty → cleared (\'\')', validate_profile_update(['fullName' => 'Ali Can', 'district' => ''], 'MASTER')['values']['district'] === '');
check('district too long rejected', isset(validate_profile_update(['fullName' => 'Ali Can', 'district' => str_repeat('x', 81)], 'MASTER')['errors']['district']));
check('district with markup rejected', isset(validate_profile_update(['fullName' => 'Ali Can', 'district' => 'Kadı<köy'], 'MASTER')['errors']['district']));
check('customers may set a district too (future use)', validate_profile_update(['fullName' => 'Ali Can', 'district' => 'Çankaya'], 'CUSTOMER')['values']['district'] === 'Çankaya');

// Work mode and warranty (pros only; absent = unchanged).
$wm = validate_profile_update(['fullName' => 'Ali Can', 'workMode' => 'remote', 'warrantyMonths' => 12], 'MASTER');
check('work mode upper-cased and kept', $wm['errors'] === [] && $wm['values']['workMode'] === 'REMOTE');
check('warranty months kept', $wm['values']['warrantyMonths'] === 12);
check('warranty as digit string accepted', validate_profile_update(['fullName' => 'Ali Can', 'warrantyMonths' => '6'], 'MASTER')['values']['warrantyMonths'] === 6);
check('warranty 0 clears', validate_profile_update(['fullName' => 'Ali Can', 'warrantyMonths' => 0], 'MASTER')['values']['warrantyMonths'] === 0);
check('warranty over 60 rejected', isset(validate_profile_update(['fullName' => 'Ali Can', 'warrantyMonths' => 61], 'MASTER')['errors']['warrantyMonths']));
check('warranty negative / text rejected', isset(validate_profile_update(['fullName' => 'Ali Can', 'warrantyMonths' => -1], 'MASTER')['errors']['warrantyMonths']) && isset(validate_profile_update(['fullName' => 'Ali Can', 'warrantyMonths' => 'bir yıl'], 'MASTER')['errors']['warrantyMonths']));
check('unknown work mode rejected', isset(validate_profile_update(['fullName' => 'Ali Can', 'workMode' => 'TELEPATHY'], 'MASTER')['errors']['workMode']));
check('absent work mode / warranty untouched', !isset(validate_profile_update(['fullName' => 'Ali Can'], 'MASTER')['values']['workMode']) && !isset(validate_profile_update(['fullName' => 'Ali Can'], 'MASTER')['values']['warrantyMonths']));
check('customers ignore work mode', !isset(validate_profile_update(['fullName' => 'Ali Can', 'workMode' => 'REMOTE'], 'CUSTOMER')['values']['workMode']));
$k3 = ['fullName'=>'Ali Can','city'=>'Konya','serviceDistricts'=>['Meram','Selçuklu','Karatay']];
$areas = validate_profile_update($k3, 'MASTER')['values'];
check('K3 primary area for legacy clients', $areas['district'] === 'Meram'
    && json_decode($areas['serviceDistricts'],true) === $k3['serviceDistricts']);
foreach ([['Meram','Kadıköy'], ['Meram','Meram'], [['Meram']], 'Meram'] as $bad) {
    check('invalid districts', isset(validate_profile_update(['serviceDistricts'=>$bad]+$k3, 'MASTER')['errors']['serviceDistricts']));
}
check('non-pro cannot set coverage', !isset(validate_profile_update($k3,'CUSTOMER')['values']['serviceDistricts']));
$wmPayload = me_user_payload(['id' => 1, 'full_name' => 'A B', 'role' => 'MASTER'], ['work_mode' => 'HYBRID', 'warranty_months' => '6']);
check('payload carries workMode and warrantyMonths', $wmPayload['workMode'] === 'HYBRID' && $wmPayload['warrantyMonths'] === 6);
check('payload defaults work mode to ONSITE', me_user_payload(['id' => 1, 'full_name' => 'A B', 'role' => 'MASTER'], [])['workMode'] === 'ONSITE');
check('migration adds work_mode and warranty_months', str_contains((string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_22_profile_work_mode_warranty.sql'), "ADD COLUMN work_mode ENUM('ONSITE', 'REMOTE', 'WORKSHOP', 'HYBRID')"));

$schema = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
check('schema: pro_social_profiles.district has no placeholder default', preg_match("/pro_social_profiles \(.*?district VARCHAR\(80\) NOT NULL DEFAULT '',/s", $schema) === 1);
check('migration drops the Kadıköy placeholder', str_contains((string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_21_profile_district.sql'), "ALTER COLUMN district SET DEFAULT ''"));
$me = (string)file_get_contents(__DIR__ . '/../../api/me.php');
check('me.php stores district on update and become_pro', substr_count($me, "'district' => 'district'") === 1 && substr_count($me, 'district = :d') === 1 && substr_count($me, 'city, district) VALUES') === 1);
check('me.php loads district', str_contains($me, 'AS city, sp.district,'));
check('me.php stores and loads work mode + warranty', str_contains($me, 'work_mode = COALESCE(?, work_mode)') && str_contains($me, "'warrantyMonths' => 'warranty_months'") && str_contains($me, 'sp.work_mode, sp.warranty_months'));
check('schema has work_mode + warranty_months', str_contains($schema, "work_mode ENUM('ONSITE', 'REMOTE', 'WORKSHOP', 'HYBRID') NOT NULL DEFAULT 'ONSITE'") && str_contains($schema, 'warranty_months TINYINT UNSIGNED NOT NULL DEFAULT 0'));

$payload = me_user_payload(
    ['id' => 9, 'full_name' => 'Ali & Can', 'role' => 'MASTER', 'is_verified_master' => 1],
    ['phone' => '+905321234567', 'handle' => 'ali_can', 'profession_title' => 'Tesisat', 'city' => 'Bursa']
);
check('payload escapes name', $payload['fullName'] === 'Ali &amp; Can');
check('payload returns unescaped catalog professionTitle and match flag',
    me_user_payload(['id' => 1, 'full_name' => 'A B', 'role' => 'MASTER'], ['profession_title' => 'Özel Mobilya &amp; İç Mimari'])['professionTitle'] === 'Özel Mobilya & İç Mimari'
    && $payload['professionMatched'] === true
    && me_user_payload(['id' => 1, 'full_name' => 'A B', 'role' => 'MASTER'], ['profession_title' => 'Bilinmeyen'])['professionMatched'] === false);
check('payload masks phone', $payload['phoneMasked'] === '+90532*****67');
check('payload carries district ("" when unset)', $payload['district'] === '');
check('payload escapes district', me_user_payload(['id' => 1, 'full_name' => 'A B', 'role' => 'MASTER'], ['district' => 'Kadı<köy'])['district'] === 'Kadı&lt;köy');
check('payload prefixes handle', $payload['handle'] === '@ali_can' && $payload['isVerifiedMaster'] === true);
check('payload without profile', me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'], [])['handle'] === null);
check('short phone fully masked', mask_phone_for_owner('12345') === '*****');

// --- bio (TikTok/Instagram style profile line) -------------------------------
$bio = validate_profile_update(['fullName' => 'Ali Can', 'bio' => "  Düğün fotoğrafçısı\n İstanbul  "], 'CUSTOMER');
check('bio accepted for any role, trimmed', ($bio['values']['bio'] ?? null) === "Düğün fotoğrafçısı\n İstanbul" && $bio['errors'] === []);
$cleared = validate_profile_update(['fullName' => 'Ali Can', 'bio' => '   '], 'CUSTOMER');
check('empty bio clears it (null)', array_key_exists('bio', $cleared['values']) && $cleared['values']['bio'] === null);
check('no bio key -> bio untouched', !array_key_exists('bio', validate_profile_update(['fullName' => 'Ali Can'], 'CUSTOMER')['values']));
check('bio over 300 chars refused', isset(validate_profile_update(['fullName' => 'Ali Can', 'bio' => str_repeat('a', 301)], 'CUSTOMER')['errors']['bio']));
check('bio with markup refused', isset(validate_profile_update(['fullName' => 'Ali Can', 'bio' => 'merhaba <script>'], 'CUSTOMER')['errors']['bio']));

$stats = me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'],
    ['bio' => 'Merhaba & hoş geldin', 'followers_count' => '3', 'following_count' => 4, 'likes_count' => '12', 'posts_count' => 2]);
check('payload carries escaped bio', $stats['bio'] === 'Merhaba &amp; hoş geldin');
check('payload carries counts as ints', $stats['followersCount'] === 3 && $stats['followingCount'] === 4
    && $stats['likesCount'] === 12 && $stats['postsCount'] === 2);
$none = me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'], []);
check('payload without stats: zeros and null bio', $none['bio'] === null && $none['followersCount'] === 0 && $none['likesCount'] === 0);
check('no avatar -> avatarUrl null', array_key_exists('avatarUrl', $none) && $none['avatarUrl'] === null);
$withAvatar = me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'],
    ['avatar_path' => str_repeat('a', 32) . '.jpg']);
check('avatar -> public /uploads/avatars URL', str_ends_with((string)$withAvatar['avatarUrl'], '/uploads/avatars/' . str_repeat('a', 32) . '.jpg'));
check('odd stored name is never turned into a URL', me_user_payload(['id' => 1, 'full_name' => 'X Y', 'role' => 'CUSTOMER'],
    ['avatar_path' => '../etc/passwd'])['avatarUrl'] === null);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
