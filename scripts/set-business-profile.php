<?php
declare(strict_types=1);

/**
 * Server CLI: create or correct a pro account's business profile. A new
 * profile starts PENDING; the review itself is done in the admin panel
 * (İşletme Profilleri). --verify / --disable go through the same decision
 * table and audit log as the panel (actor "CLI"). No self-service claim.
 *
 *   php scripts/set-business-profile.php --user-id=12 --legal-name="..." \
 *     --brand-mark="..." --categories=TEA_BOILER,WATER_TREATMENT \
 *     [--area="Türkiye geneli"] [--website=https://...] \
 *     [--verify | --disable --reason="en az 10 karakter"]
 * The brand mark is stored as a draft; only the panel approves it.
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}
require_once __DIR__ . '/../includes/business_review.php';

$o = getopt('', ['user-id:', 'legal-name:', 'brand-mark:', 'categories:', 'area::', 'website::', 'verify', 'disable', 'reason::']);
try {
    $uid = (int)($o['user-id'] ?? 0);
    $legal = trim((string)($o['legal-name'] ?? ''));
    $mark  = trim((string)($o['brand-mark'] ?? ''));
    if ($uid <= 0 || $legal === '' || mb_strlen($legal) > 200 || $mark === '' || mb_strlen($mark) > 80) {
        throw new InvalidArgumentException('--user-id, --legal-name (<=200) ve --brand-mark (<=80) gerekli.');
    }
    $cats = normalize_business_categories(explode(',', (string)($o['categories'] ?? '')));
    $area = trim((string)($o['area'] ?? 'Türkiye geneli')) ?: 'Türkiye geneli';
    $web  = normalize_business_website($o['website'] ?? null);
} catch (InvalidArgumentException $e) {
    fwrite(STDERR, $e->getMessage() . "\n");
    exit(2);
}
$pdo = db();
$pro = $pdo->prepare('SELECT 1 FROM users u JOIN pro_social_profiles p ON p.user_id = u.id WHERE u.id = :u AND u.role = "MASTER" AND u.is_active = 1');
$pro->execute([':u' => $uid]);
if (!$pro->fetchColumn()) {
    fwrite(STDERR, "Kullanıcı aktif bir uzman (MASTER) profili değil.\n");
    exit(2);
}
$cli = ['id' => null, 'role' => 'CLI'];
$exists = $pdo->prepare('SELECT version FROM business_profiles WHERE user_id = :u');
$exists->execute([':u' => $uid]);
$version = $exists->fetchColumn();
try {
    if ($version === false) {
        $pdo->beginTransaction();
        $pdo->prepare('INSERT INTO business_profiles (user_id, legal_name, brand_mark, categories_json, service_area, website_url)
            VALUES (:u, :l, :m, :c, :a, :w)')
            ->execute([':u' => $uid, ':l' => $legal, ':m' => $mark, ':c' => json_encode($cats), ':a' => $area, ':w' => $web]);
        admin_audit($cli, 'BUSINESS_CREATED', 'BUSINESS_PROFILE', (string)$uid, null, ['status' => 'PENDING'], 'CLI');
        $pdo->commit();
        $version = 1;
    } else {
        $version = business_apply_update($pdo, $cli, $uid, (int)$version, [
            'legal_name' => $legal, 'brand_mark' => $mark, 'categories' => $cats, 'service_area' => $area, 'website_url' => $web,
        ], 'CLI ile güncellendi')['version'];
    }
    if (isset($o['verify'])) {
        business_apply_decision($pdo, $cli, $uid, 'verify', (int)$version, (string)($o['reason'] ?? ''));
    } elseif (isset($o['disable'])) {
        business_apply_decision($pdo, $cli, $uid, 'disable', (int)$version, (string)($o['reason'] ?? ''));
    }
} catch (BusinessReviewError $e) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    fwrite(STDERR, $e->errorCode . "\n");
    exit(2);
}
echo "ok user $uid\n";
