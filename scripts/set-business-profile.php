<?php
declare(strict_types=1);

/**
 * Admin CLI: create/update a pro account's business profile and (with
 * --verify) mark it verified. Run on the server by the owner after checking
 * the business's documents; there is no self-service claim of a brand.
 *
 *   php scripts/set-business-profile.php --user-id=12 --legal-name="..." \
 *     --brand-mark="..." --categories=TEA_BOILER,WATER_TREATMENT \
 *     [--area="Türkiye geneli"] [--website=https://...] [--verify|--unverify]
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/business_profile.php';

$o = getopt('', ['user-id:', 'legal-name:', 'brand-mark:', 'categories:', 'area::', 'website::', 'verify', 'unverify']);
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
    fwrite(STDERR, "Kullanıcı aktif bir usta (MASTER) profili değil.\n");
    exit(2);
}
$verified = isset($o['verify']) ? 'UTC_TIMESTAMP()' : (isset($o['unverify']) ? 'NULL' : 'verified_at');
$pdo->prepare('INSERT INTO business_profiles (user_id, legal_name, brand_mark, categories_json, service_area, website_url, verified_at)
    VALUES (:u, :l, :m, :c, :a, :w, ' . (isset($o['verify']) ? 'UTC_TIMESTAMP()' : 'NULL') . ')
    ON DUPLICATE KEY UPDATE legal_name = VALUES(legal_name), brand_mark = VALUES(brand_mark),
      categories_json = VALUES(categories_json), service_area = VALUES(service_area),
      website_url = VALUES(website_url), verified_at = ' . $verified)
    ->execute([':u' => $uid, ':l' => $legal, ':m' => $mark, ':c' => json_encode($cats), ':a' => $area, ':w' => $web]);
log_security_audit('BUSINESS_PROFILE_SET', 'USER', (string)$uid, ['categories' => $cats, 'verify' => isset($o['verify'])]);
echo "ok user $uid\n";
