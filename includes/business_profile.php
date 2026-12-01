<?php
declare(strict_types=1);

/**
 * Business profiles (database/migrations/2026_12_13_business_profiles.sql).
 * A verified business is still a pro account: requests go through the normal
 * direct-hire lead flow (leads.target_pro_user_id) and stay inside Ustanomi.
 * Nothing here talks to an outside system, and no price/stock is stored.
 */

/**
 * Category code => [label, category text of the request (leads.category is
 * free text). Not added to the profession clusters: those mirror a server ENUM.
 */
const USTANOMI_BUSINESS_CATEGORIES = [
    'TEA_BOILER'         => ['Çay Kazanı & Semaver', 'Çay Kazanı & Semaver'],
    'INDUSTRIAL_KITCHEN' => ['Endüstriyel Mutfak', 'Endüstriyel Mutfak'],
    'WATER_TREATMENT'    => ['Su Arıtma', 'Su Arıtma'],
    'TECH_SERVICE'       => ['Teknik Servis', 'Teknik Servis'],
    'SPARE_PARTS'        => ['Yedek Parça', 'Yedek Parça'],
];

/** Known codes only, once each, in the given order; at least one. */
function normalize_business_categories(mixed $raw): array
{
    if (!is_array($raw)) {
        throw new InvalidArgumentException('Kategori listesi geçersiz.');
    }
    $out = [];
    foreach ($raw as $c) {
        if (is_string($c) && isset(USTANOMI_BUSINESS_CATEGORIES[$c]) && !in_array($c, $out, true)) {
            $out[] = $c;
        }
    }
    if ($out === []) {
        throw new InvalidArgumentException('En az bir geçerli kategori gerekli.');
    }
    return $out;
}

/** https only, no credentials in the URL; null for empty. */
function normalize_business_website(mixed $raw): ?string
{
    $u = trim((string)($raw ?? ''));
    if ($u === '') {
        return null;
    }
    $p = parse_url($u);
    if (!is_array($p) || ($p['scheme'] ?? '') !== 'https' || empty($p['host'])
        || isset($p['user']) || isset($p['pass']) || mb_strlen($u) > 255) {
        throw new InvalidArgumentException('Web adresi https:// ile başlamalı.');
    }
    return $u;
}

/**
 * Public view of a row, or null while it is not verified (an unverified
 * business never shows a brand on a profile).
 * @param array<string, mixed>|null $row
 */
function business_profile_view(?array $row): ?array
{
    if ($row === null || empty($row['verified_at'])) {
        return null;
    }
    $codes = json_decode((string)($row['categories_json'] ?? '[]'), true);
    $cats  = [];
    foreach (is_array($codes) ? $codes : [] as $c) {
        if (is_string($c) && isset(USTANOMI_BUSINESS_CATEGORIES[$c])) {
            [$label, $requestCategory] = USTANOMI_BUSINESS_CATEGORIES[$c];
            $cats[] = ['code' => $c, 'label' => $label, 'requestCategory' => $requestCategory];
        }
    }
    return [
        'legalName'   => (string)$row['legal_name'],
        'brandMark'   => (string)$row['brand_mark'],
        'categories'  => $cats,
        'serviceArea' => (string)$row['service_area'],
        'websiteUrl'  => $row['website_url'] !== null ? (string)$row['website_url'] : null,
        'verified'    => true,
        // Requests made here are Ustanomi leads; there is no link to the
        // business's own service system (yet).
        'externalServiceLinked' => false,
    ];
}

function business_profile_for(PDO $pdo, int $userId): ?array
{
    $q = $pdo->prepare('SELECT legal_name, brand_mark, categories_json, service_area, website_url, verified_at
        FROM business_profiles WHERE user_id = :u');
    $q->execute([':u' => $userId]);
    $row = $q->fetch();
    return business_profile_view(is_array($row) ? $row : null);
}
