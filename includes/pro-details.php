<?php

declare(strict_types=1);

/**
 * A pro's working hours and price menu (pro_social_profiles.availability_mode,
 * open_hour, close_hour, price_menu_json). Pure validation, tested without a
 * DB in tests/php/pro_details_test.php. The menu keeps the shape the older
 * web client already stored: {title, priceTl, pricingType, durationLabel?}.
 */

const PRO_AVAILABILITY_MODES = ['AUTO', 'OPEN', 'CLOSED', 'ON_DUTY_24_7'];
const PRO_PRICING_TYPES = ['FIXED', 'STARTING_FROM', 'HOURLY'];
const PRO_PRICE_MENU_MAX = 12;
const PRO_PRICE_MAX_TL = 1000000;

/**
 * @return array{errors: array<string, string>, values: array{mode?: string, openHour?: int, closeHour?: int}}
 */
function pro_hours_validate(mixed $mode, mixed $openHour, mixed $closeHour): array
{
    $errors = [];
    $mode = strtoupper(trim((string)$mode));
    if (!in_array($mode, PRO_AVAILABILITY_MODES, true)) {
        $errors['availabilityMode'] = 'Geçersiz çalışma durumu.';
    }
    $ok = static fn(mixed $v): bool => is_int($v) || (is_string($v) && preg_match('/^\d{1,2}$/', $v) === 1);
    if (!$ok($openHour) || !$ok($closeHour)) {
        $errors['hours'] = 'Saatler 0-24 arasında tam sayı olmalı.';
        return ['errors' => $errors, 'values' => []];
    }
    $open = (int)$openHour;
    $close = (int)$closeHour;
    if ($open < 0 || $open > 23 || $close < 1 || $close > 24 || $close <= $open) {
        $errors['hours'] = 'Kapanış saati açılıştan sonra olmalı (ör. 08-20).';
    }
    return ['errors' => $errors, 'values' => $errors === [] ? ['mode' => $mode, 'openHour' => $open, 'closeHour' => $close] : []];
}

/** One clean menu row, or null when the row is not usable. */
function pro_price_item(mixed $row): ?array
{
    if (!is_array($row)) {
        return null;
    }
    // Angle brackets and control characters go (the text can never become
    // markup, so it is sent as plain text, not HTML-escaped: an escaped "&"
    // would grow on every edit); runs of whitespace collapse to one space.
    $clean = static fn(mixed $v): string => trim((string)preg_replace('/[\x00-\x1F\x7F\s]+/u', ' ', str_replace(['<', '>'], '', (string)$v)));
    $title = $clean($row['title'] ?? '');
    $price = $row['priceTl'] ?? null;
    if ($title === '' || mb_strlen($title) > 60 || !(is_int($price) || is_float($price) || (is_string($price) && is_numeric($price)))) {
        return null;
    }
    $price = round((float)$price, 2);
    if ($price <= 0 || $price > PRO_PRICE_MAX_TL) {
        return null;
    }
    $type = strtoupper(trim((string)($row['pricingType'] ?? 'FIXED')));
    $item = [
        'title'       => $title,
        'priceTl'     => $price,
        'pricingType' => in_array($type, PRO_PRICING_TYPES, true) ? $type : 'FIXED',
    ];
    $duration = $clean($row['durationLabel'] ?? '');
    if ($duration !== '') {
        $item['durationLabel'] = mb_substr($duration, 0, 40);
    }
    return $item;
}

/**
 * Strict: what a pro submits. Any unusable row is an error (nothing is
 * silently dropped from what they typed).
 *
 * @return array{errors: array<string, string>, items: list<array>}
 */
function pro_price_menu_validate(mixed $raw): array
{
    if (!is_array($raw) || !array_is_list($raw)) {
        return ['errors' => ['priceMenu' => 'Fiyat listesi geçersiz.'], 'items' => []];
    }
    if (count($raw) > PRO_PRICE_MENU_MAX) {
        return ['errors' => ['priceMenu' => 'En fazla ' . PRO_PRICE_MENU_MAX . ' fiyat kalemi ekleyebilirsiniz.'], 'items' => []];
    }
    $items = [];
    foreach ($raw as $i => $row) {
        $item = pro_price_item($row);
        if ($item === null) {
            return ['errors' => ['priceMenu' => ($i + 1) . '. kalem: başlık (en fazla 60 karakter) ve 0 ile ' . PRO_PRICE_MAX_TL . ' TL arası fiyat gerekli.'], 'items' => []];
        }
        $items[] = $item;
    }
    return ['errors' => [], 'items' => $items];
}

/** Lenient: what is shown. Unusable stored rows (older clients) are skipped. */
function pro_price_menu_read(?string $json): array
{
    $raw = $json === null || $json === '' ? [] : json_decode($json, true);
    if (!is_array($raw)) {
        return [];
    }
    $items = array_values(array_filter(array_map('pro_price_item', array_values($raw))));
    return array_slice($items, 0, PRO_PRICE_MENU_MAX);
}

/** Whether the pro takes work at $hour (0-23, Europe/Istanbul). */
function pro_open_now(string $mode, int $openHour, int $closeHour, int $hour): bool
{
    return match ($mode) {
        'OPEN', 'ON_DUTY_24_7' => true,
        'CLOSED'               => false,
        default                => $hour >= $openHour && $hour < $closeHour,
    };
}

/** Hour of day in Türkiye (UTC+3 all year), from a unix timestamp. */
function pro_istanbul_hour(int $unix): int
{
    return (int)gmdate('G', $unix + 3 * 3600);
}
