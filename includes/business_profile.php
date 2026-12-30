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
 * Public view of a row, or null unless an admin verified it (review_status,
 * api/admin/business.php). The brand mark is a draft until approved on its
 * own (brand_mark_approved); until then only the legal name is shown.
 * @param array<string, mixed>|null $row
 */
function business_profile_view(?array $row): ?array
{
    if ($row === null || ($row['review_status'] ?? '') !== 'VERIFIED') {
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
        'brandMark'   => (int)($row['brand_mark_approved'] ?? 0) === 1 ? (string)$row['brand_mark'] : null,
        'categories'  => $cats,
        'serviceArea' => (string)$row['service_area'],
        'websiteUrl'  => $row['website_url'] !== null ? (string)$row['website_url'] : null,
        'verified'    => true,
        // Requests made here are Ustanomi leads; there is no link to the
        // business's own service software yet.
        'externalServiceLinked' => false,
    ];
}

function business_profile_for(PDO $pdo, int $userId): ?array
{
    $q = $pdo->prepare('SELECT legal_name, brand_mark, brand_mark_approved, categories_json, service_area, website_url, review_status
        FROM business_profiles WHERE user_id = :u');
    $q->execute([':u' => $userId]);
    $row = $q->fetch();
    return business_profile_view(is_array($row) ? $row : null);
}

/** Review states (business_profiles.review_status). */
const USTANOMI_BUSINESS_STATUSES = ['PENDING', 'NEEDS_INFO', 'VERIFIED', 'REJECTED', 'DISABLED'];

/**
 * Admin decisions: allowed from-states, target state, and whether a reason
 * (>= 10 chars, goes to review_note and the audit log) is required. The one
 * table both the panel and the CLI go through.
 */
const USTANOMI_BUSINESS_DECISIONS = [
    'verify'     => ['from' => ['PENDING', 'NEEDS_INFO', 'DISABLED'], 'to' => 'VERIFIED', 'reason' => false],
    'needs_info' => ['from' => ['PENDING'], 'to' => 'NEEDS_INFO', 'reason' => true],
    'reject'     => ['from' => ['PENDING', 'NEEDS_INFO'], 'to' => 'REJECTED', 'reason' => true],
    'disable'    => ['from' => ['VERIFIED'], 'to' => 'DISABLED', 'reason' => true],
    'reopen'     => ['from' => ['REJECTED', 'DISABLED'], 'to' => 'PENDING', 'reason' => true],
];

/**
 * Next state for a decision, 'same' when the profile is already there (a
 * repeated request: no change, no second audit entry), or an error code.
 * @return array{ok: bool, to?: string, same?: bool, error?: string}
 */
function business_decision_target(string $decision, string $current): array
{
    $d = USTANOMI_BUSINESS_DECISIONS[$decision] ?? null;
    if ($d === null) {
        return ['ok' => false, 'error' => 'INVALID_DECISION'];
    }
    if ($current === $d['to']) {
        return ['ok' => true, 'to' => $d['to'], 'same' => true];
    }
    if (!in_array($current, $d['from'], true)) {
        return ['ok' => false, 'error' => 'INVALID_TRANSITION'];
    }
    return ['ok' => true, 'to' => $d['to'], 'same' => false];
}

/** Decisions allowed from a state (what the panel offers). @return list<string> */
function business_decisions_from(string $current): array
{
    $out = [];
    foreach (USTANOMI_BUSINESS_DECISIONS as $name => $d) {
        if (in_array($current, $d['from'], true)) {
            $out[] = $name;
        }
    }
    return $out;
}

