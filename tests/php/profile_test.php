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
check('payload masks phone', $payload['phoneMasked'] === '+90532*****67');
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
