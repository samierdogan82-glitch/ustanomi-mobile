<?php
declare(strict_types=1);

/** Empty province lists allow a typed district, just like the request form. */
function service_district_valid(string $city, mixed $district): bool
{
    static $areas;
    $areas ??= json_decode(file_get_contents(__DIR__ . '/lead-areas.json'), true, 8, JSON_THROW_ON_ERROR);
    return isset($areas[$city]) && is_string($district)
        && preg_match("/^(?:19 )?[\p{L}][\p{L} .'-]{1,79}$/uD", $district)
        && (!$areas[$city] || in_array($district, $areas[$city], true));
}

// Existing jobs and profiles keep their original titles. No substring or
// cluster match: a shared HOME_TECH code is not enough to qualify a pro.
const SERVICE_ALIASES = [
    'Özel Mobilya & İç Mimari' => ['Mobilya Montaj', 'Mobilya', 'Mobilya ustası', 'İç mimar'],
    'Tadilat & Dekorasyon' => ['Genel Tadilat', 'Boya & Badana', 'Boyacı'],
    'Klima & İklimlendirme' => ['Klima & Kombi', 'Klima teknisyeni', 'Klimacı'],
    'Oto Detailing & Kaplama' => ['Oto Detailing', 'PPF Kaplama'],
    'Elektrik' => ['Elektrikçi'],
    'Tesisat' => ['Tesisatçı'],
];

function service_category(string $title): string
{
    $title = trim(str_replace('&amp;', '&', $title));
    foreach (SERVICE_ALIASES as $category => $aliases) {
        if (in_array($title, $aliases, true)) {
            return $category;
        }
    }
    return $title;
}

/** SQL is built only from these fixed column names and static aliases. */
function service_category_sql(string $column): string
{
    if (!in_array($column, ['leads.category', 'p.profession_title'], true)) {
        throw new InvalidArgumentException('Geçersiz hizmet alanı.');
    }
    $value = "TRIM(REPLACE($column, '&amp;', '&'))";
    $sql = "CASE $value";
    foreach (SERVICE_ALIASES as $category => $aliases) {
        foreach ($aliases as $alias) {
            $sql .= " WHEN '$alias' THEN '$category'";
        }
    }
    return "$sql ELSE $value END";
}
