<?php
declare(strict_types=1);

require_once __DIR__ . '/pdo-security-bootstrap.php';
require_once __DIR__ . '/pro-details.php';

function public_pro_handle(mixed $handle): ?string
{
    return is_string($handle) && preg_match('/^[a-z0-9_]{2,64}$/D', $handle) === 1
        && mask_phone_numbers($handle) === $handle ? $handle : null;
}

/** Old clients could store arbitrary JSON. Project every menu item, too. */
function public_pro_prices(?string $json): array
{
    $rows = json_decode($json ?? '', true, 8);
    if (!is_array($rows) || !array_is_list($rows)) {
        return [];
    }
    $items = [];
    foreach ($rows as $row) {
        if (!is_array($row) || !is_string($row['title'] ?? null)
            || !is_string($row['durationLabel'] ?? '') || !is_string($row['pricingType'] ?? '')) {
            continue;
        }
        $item = pro_price_item($row);
        if ($item !== null) {
            $item['title'] = mask_phone_numbers($item['title']);
            if (isset($item['durationLabel'])) {
                $item['durationLabel'] = mask_phone_numbers($item['durationLabel']);
            }
            $items[] = $item;
            if (count($items) === PRO_PRICE_MENU_MAX) {
                break;
            }
        }
    }
    return $items;
}

function public_pro_find(PDO $pdo, string $handle): ?array
{
    $stmt = $pdo->prepare(
        "SELECT p.handle, p.profession_title, p.city, p.district, p.availability_mode,
                p.open_hour, p.close_hour, p.response_time_minutes, p.price_menu_json, u.is_verified_master
           FROM pro_social_profiles p
           JOIN users u ON u.id = p.user_id
          WHERE p.handle = :handle AND u.role = 'MASTER'
            AND u.is_active = 1 AND u.is_suspended = 0
            AND u.deleted_at IS NULL AND u.deletion_requested_at IS NULL
          LIMIT 1"
    );
    $stmt->execute([':handle' => $handle]);
    $row = $stmt->fetch(PDO::FETCH_ASSOC);
    // A case/accent-insensitive DB collation must not create another public URL.
    if (!$row || $row['handle'] !== $handle) {
        return null;
    }
    return [
        'handle' => $handle,
        // No separately approved public name exists in the current schema.
        'displayName' => $handle,
        'professionTitle' => mask_phone_numbers((string)$row['profession_title']),
        'city' => mask_phone_numbers((string)$row['city']),
        'district' => mask_phone_numbers((string)$row['district']),
        'availabilityMode' => (string)$row['availability_mode'],
        'openHour' => (int)$row['open_hour'],
        'closeHour' => (int)$row['close_hour'],
        'responseTimeMinutes' => (int)$row['response_time_minutes'],
        'isVerifiedPro' => (bool)$row['is_verified_master'],
        'priceMenu' => public_pro_prices($row['price_menu_json']),
    ];
}
