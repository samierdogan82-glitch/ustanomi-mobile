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
// Mobilya Montaj is distinct from Özel Mobilya & İç Mimari (bespoke woodwork).
const SERVICE_ALIASES = [
    'Özel Mobilya & İç Mimari' => ['Mobilya', 'Mobilya ustası', 'İç mimar'],
    'Tadilat & Dekorasyon' => ['Genel Tadilat', 'Boya & Badana', 'Boyacı'],
    'Klima & İklimlendirme' => ['Klima & Kombi', 'Klima teknisyeni', 'Klimacı'],
    'Oto Detailing & Kaplama' => ['Oto Detailing', 'PPF Kaplama'],
    'Elektrik' => ['Elektrikçi'],
    'Tesisat' => ['Tesisatçı'],
];

/** Canonical catalog professions (mirrors Flutter kProfessionClusters, without duplicates). */
const SERVICE_PROFESSIONS = [
    'Özel Mobilya & İç Mimari', 'Tadilat & Dekorasyon', 'Klima & İklimlendirme',
    'Elektrik', 'Tesisat', 'Mobilya Montaj', 'Temizlik', 'Bahçe & Peyzaj',
    'Oto Detailing & Kaplama', 'Oto Servis', 'Oto Elektrik', 'Lastik & Jant', 'Nakliyat', 'Kurye',
    'Yazılım & Web', 'Grafik Tasarım', 'Sosyal Medya', 'Video Kurgu & Animasyon', 'Bilgisayar & Telefon Servisi',
    'Fotoğraf & Video', 'Organizasyon', 'Müzik & DJ', 'İkram & Catering',
    'Resim & İllüstrasyon', 'Müzik & Enstrüman Dersi', 'El Sanatları', 'Dans & Tiyatro', 'Yazarlık & Çeviri', 'Seslendirme & Dublaj',
    'Kuaför & Berber', 'Güzellik & Bakım', 'Spor Eğitmeni', 'Diyetisyen', 'Masaj & Terapi', 'Evcil Hayvan Bakımı',
    'Özel Ders', 'Dil Eğitimi', 'Psikolojik Danışmanlık', 'Kariyer & Koçluk', 'Muhasebe', 'Hukuki Danışmanlık',
];

// Root cause of '&amp;' cleanup below: legacy payloads ran catalog titles through
// e() (HTML escaping) into JSON, and older clients saved '&amp;' back to DB.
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

function service_profession_known(string $title): bool
{
    return in_array(service_category($title), SERVICE_PROFESSIONS, true);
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
