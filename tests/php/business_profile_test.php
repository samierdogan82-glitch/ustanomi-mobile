<?php
declare(strict_types=1);

// Business profiles: validation, public view, wiring. php tests/php/business_profile_test.php

require_once __DIR__ . '/../../includes/business_profile.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}
function throws(callable $f): bool
{
    try {
        $f();
    } catch (InvalidArgumentException) {
        return true;
    }
    return false;
}

check('categories: known codes, once, in order', normalize_business_categories(['WATER_TREATMENT', 'X', 'TEA_BOILER', 'WATER_TREATMENT']) === ['WATER_TREATMENT', 'TEA_BOILER']);
check('categories: none valid is refused', throws(fn() => normalize_business_categories(['PRICE', 'STOCK'])));
check('categories: non-array is refused', throws(fn() => normalize_business_categories('TEA_BOILER')));
check('website: https kept', normalize_business_website('https://www.example.com/x') === 'https://www.example.com/x');
check('website: empty is null', normalize_business_website('') === null);
check('website: http refused', throws(fn() => normalize_business_website('http://example.com')));
check('website: javascript: refused', throws(fn() => normalize_business_website('javascript:alert(1)')));
check('website: credentials refused', throws(fn() => normalize_business_website('https://u:p@example.com')));

$row = [
    'legal_name' => 'Örnek Endüstriyel Mutfak Ltd. Şti.', 'brand_mark' => 'örnek | MARKA',
    'categories_json' => '["TEA_BOILER","SPARE_PARTS","GONE"]', 'service_area' => 'Türkiye geneli',
    'website_url' => 'https://www.example.com', 'verified_at' => null,
];
check('unverified business is not shown', business_profile_view($row) === null);
check('missing row is not shown', business_profile_view(null) === null);
check('verified_at alone is not enough (review_status decides)', business_profile_view(['verified_at' => '2026-12-01 10:00:00'] + $row) === null);
foreach (['PENDING', 'NEEDS_INFO', 'REJECTED', 'DISABLED'] as $st) {
    check("status $st is not public", business_profile_view(['review_status' => $st] + $row) === null);
}
$draft = business_profile_view(['review_status' => 'VERIFIED', 'brand_mark_approved' => 0] + $row);
check('verified, brand mark not approved: legal name only, no mark', $draft !== null && $draft['brandMark'] === null && $draft['legalName'] === $row['legal_name']);
$v = business_profile_view(['review_status' => 'VERIFIED', 'brand_mark_approved' => 1] + $row);
check('verified view: names as stored', $v !== null && $v['legalName'] === $row['legal_name'] && $v['brandMark'] === 'örnek | MARKA');
check('verified view: unknown category dropped, request category kept', $v !== null
    && array_column($v['categories'], 'code') === ['TEA_BOILER', 'SPARE_PARTS']
    && $v['categories'][0]['requestCategory'] === 'Çay Kazanı & Semaver');
check('verified view: says no outside service link', $v !== null && $v['externalServiceLinked'] === false);
check('view never carries price or stock', $v !== null && !array_key_exists('price', $v) && !array_key_exists('stock', $v));

check('request category text fits leads.category (80)', max(array_map(static fn(array $c): int => mb_strlen($c[1]), USTANOMI_BUSINESS_CATEGORIES)) <= 80);

$social = (string)file_get_contents(__DIR__ . '/../../api/social.php');
check('profile returns the verified business view', str_contains($social, "'business'            => business_profile_for(\$pdo, \$proId)"));
$del = (string)file_get_contents(__DIR__ . '/../../includes/account-deletion.php');
check('account deletion removes the business profile', str_contains($del, 'DELETE FROM business_profiles WHERE user_id = :uid'));
$cli = (string)file_get_contents(__DIR__ . '/../../scripts/set-business-profile.php');
check('only the CLI sets/verifies (no web endpoint)', str_contains($cli, "PHP_SAPI !== 'cli'") && !str_contains($social, 'INSERT INTO business_profiles'));

exit($failures === 0 ? 0 : 1);
