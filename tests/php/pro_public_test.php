<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/pro-public.php';

function check(bool $ok, string $label): void
{
    if (!$ok) {
        throw new RuntimeException("FAIL $label");
    }
    echo "PASS $label\n";
}

foreach ([null, '', 'a', 'Ab', 'ba-1', 'şü', '@ab', ' ab', "ab\n", ['ab'], str_repeat('x', 65)] as $i => $bad) {
    check(public_pro_handle($bad) === null, "reject invalid handle $i");
}
foreach (['a_', 'usta_09', str_repeat('z', 64)] as $good) {
    check(public_pro_handle($good) === $good, 'accept length ' . strlen($good));
}
$pdo = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$pdo->exec("CREATE TABLE users(id INTEGER, role TEXT, full_name TEXT, is_active INT, is_suspended INT,
    deleted_at TEXT, deletion_requested_at TEXT, is_verified_master INT)");
$pdo->exec("CREATE TABLE pro_social_profiles(user_id INTEGER, handle TEXT COLLATE NOCASE, profession_title TEXT,
    city TEXT, district TEXT, availability_mode TEXT, open_hour INT, close_hour INT, response_time_minutes INT,
    price_menu_json TEXT, cluster_code TEXT)");
$pdo->exec("INSERT INTO users VALUES (1,'MASTER','PRIVATE',1,0,NULL,NULL,1)");
$menu = json_encode([
    ['title' => 'A & B', 'priceTl' => 90, 'phone' => 'PRIVATE', 'address' => 'PRIVATE', 'userId' => 5],
    ['title' => ['document' => 'PRIVATE'], 'priceTl' => 9],
]);
$pdo->prepare("INSERT INTO pro_social_profiles VALUES
    (1,'usta_09','Bakım & Montaj','Konya','Karatay','AUTO',8,19,10,?,'PRIVATE')")->execute([$menu]);
$profile = public_pro_find($pdo, 'usta_09');
check($profile === [
    'handle' => 'usta_09', 'displayName' => 'usta_09', 'professionTitle' => 'Bakım & Montaj',
    'city' => 'Konya', 'district' => 'Karatay', 'availabilityMode' => 'AUTO',
    'openHour' => 8, 'closeHour' => 19, 'responseTimeMinutes' => 10, 'isVerifiedPro' => true,
    'priceMenu' => [['title' => 'A & B', 'priceTl' => 90.0, 'pricingType' => 'FIXED']],
], 'exact allowlist, handle fallback, nested menu, unescaped ampersands');
check(!str_contains(json_encode($profile), 'PRIVATE'), 'no private fields');
check(public_pro_find($pdo, 'usta') === null, 'partial match');
check(public_pro_find($pdo, 'usta_08') === null, 'missing account');
$pdo->exec("UPDATE pro_social_profiles SET handle='Usta_09'");
check(public_pro_find($pdo, 'usta_09') === null, 'case-insensitive collation cannot bypass exact match');
$pdo->exec("UPDATE pro_social_profiles SET handle='usta_09'");
foreach (["is_suspended=1", "is_active=0", "deleted_at='2026-01-01'", "deletion_requested_at='2026-01-01'", "role='CUSTOMER'"] as $case) {
    $pdo->beginTransaction();
    $pdo->exec("UPDATE users SET $case");
    check(public_pro_find($pdo, 'usta_09') === null, "hidden $case");
    $pdo->rollBack();
}
check(public_pro_prices('not-json') === [], 'bad legacy price JSON');
check(!str_contains(json_encode(public_pro_prices('[{"title":"05551234567","priceTl":1}]')), '05551234567'), 'phone masked');
