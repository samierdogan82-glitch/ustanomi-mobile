<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/social.php';

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

if ($method === 'GET') {
    $handle  = trim((string)($_GET['handle'] ?? ''));
    $cluster = trim((string)($_GET['cluster'] ?? ''));

    $sql    = 'SELECT p.user_id, p.handle, p.profession_title, p.cluster_code, p.city, p.district,
                      p.availability_mode, p.open_hour, p.close_hour, p.response_time_minutes,
                      p.followers_count, p.price_menu_json, p.story_highlights_json, p.media_grid_json,
                      u.full_name, u.is_verified_master
               FROM pro_social_profiles p
               INNER JOIN users u ON u.id = p.user_id AND u.is_active = 1 AND u.is_suspended = 0
               WHERE 1=1';
    $params = [];

    if ($handle !== '') {
        $sql .= ' AND p.handle = :handle';
        $params[':handle'] = ltrim($handle, '@');
    }
    if ($cluster !== '') {
        $sql .= ' AND p.cluster_code = :cluster';
        $params[':cluster'] = $cluster;
    }

    $sql .= ' ORDER BY FIELD(p.availability_mode, "ON_DUTY_24_7", "OPEN", "AUTO", "CLOSED"), p.followers_count DESC LIMIT 30';
    $stmt = db()->prepare($sql);
    $stmt->execute($params);

    $profiles = [];
    foreach ($stmt->fetchAll() as $row) {
        $profiles[] = [
            'userId'              => (int)$row['user_id'],
            'handle'              => '@' . e((string)$row['handle']),
            'displayName'         => e((string)$row['full_name']),
            'professionTitle'     => e((string)$row['profession_title']),
            'clusterCode'         => e((string)$row['cluster_code']),
            'city'                => e((string)$row['city']),
            'district'            => e((string)$row['district']),
            'availabilityMode'    => e((string)$row['availability_mode']),
            'openHour'            => (int)$row['open_hour'],
            'closeHour'           => (int)$row['close_hour'],
            'responseTimeMinutes' => (int)$row['response_time_minutes'],
            'followersCount'      => (int)$row['followers_count'],
            'isVerifiedPro'       => (int)$row['is_verified_master'] === 1,
            'priceMenu'           => json_decode((string)($row['price_menu_json'] ?? '[]'), true) ?: [],
            'storyHighlights'     => json_decode((string)($row['story_highlights_json'] ?? '[]'), true) ?: [],
            'mediaGrid'           => json_decode((string)($row['media_grid_json'] ?? '[]'), true) ?: [],
        ];
    }

    json_response(['status' => 'ok', 'profiles' => $profiles]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);

$user = require_authenticated_user(['MASTER', 'ADMIN']);

// Working hours + price menu only (the app's "Saat ve fiyatlar" screen).
// Unlike the full upsert below it never touches title, city or handle, and
// it rejects bad input instead of storing it.
if ((string)($payload['action'] ?? '') === 'update_details') {
    require_once __DIR__ . '/../includes/pro-details.php';
    enforce_waf_rate_limit('pro_details', 30, 600);
    $hours = pro_hours_validate($payload['availabilityMode'] ?? null, $payload['openHour'] ?? null, $payload['closeHour'] ?? null);
    $menu  = pro_price_menu_validate($payload['priceMenu'] ?? null);
    $errors = $hours['errors'] + $menu['errors'];
    if ($errors !== []) {
        json_response(['status' => 'error', 'message' => reset($errors), 'errors' => $errors], 400);
    }
    $upd = db()->prepare(
        'UPDATE pro_social_profiles
         SET availability_mode = :mode, open_hour = :o, close_hour = :c, price_menu_json = :menu, updated_at = NOW()
         WHERE user_id = :uid'
    );
    $upd->execute([
        ':mode' => $hours['values']['mode'], ':o' => $hours['values']['openHour'], ':c' => $hours['values']['closeHour'],
        ':menu' => json_encode($menu['items'], JSON_UNESCAPED_UNICODE), ':uid' => $user['id'],
    ]);
    $has = db()->prepare('SELECT 1 FROM pro_social_profiles WHERE user_id = :uid');
    $has->execute([':uid' => $user['id']]);
    if (!$has->fetchColumn()) {
        json_response(['status' => 'error', 'message' => 'Önce uzman profilinizi oluşturun.'], 409);
    }
    log_security_audit('PRO_DETAILS_UPDATED', 'PRO_SOCIAL_PROFILE', (string)$user['id'], ['mode' => $hours['values']['mode'], 'items' => count($menu['items'])]);
    json_response([
        'status'           => 'ok',
        'availabilityMode' => $hours['values']['mode'],
        'openHour'         => $hours['values']['openHour'],
        'closeHour'        => $hours['values']['closeHour'],
        'priceMenu'        => $menu['items'],
    ]);
}

$availabilityMode = strtoupper(trim((string)($payload['availabilityMode'] ?? 'AUTO')));
if (!in_array($availabilityMode, ['OPEN', 'CLOSED', 'ON_DUTY_24_7', 'AUTO'], true)) {
    $availabilityMode = 'AUTO';
}

$openHour        = max(0, min(23, (int)($payload['openHour'] ?? 8)));
$closeHour       = max(1, min(24, (int)($payload['closeHour'] ?? 20)));
$professionTitle = trim((string)($payload['professionTitle'] ?? 'Uzman'));
$clusterCode     = trim((string)($payload['clusterCode'] ?? 'HOME_TECH'));
$city            = trim((string)($payload['city'] ?? 'İstanbul'));
$district        = trim((string)($payload['district'] ?? 'Kadıköy'));
$rawHandle       = preg_replace('/[^a-z0-9_]/', '', strtolower(trim((string)($payload['handle'] ?? ('usta_' . $user['id'])))));
$priceMenuJson   = json_encode(is_array($payload['priceMenu'] ?? null) ? $payload['priceMenu'] : [], JSON_UNESCAPED_UNICODE);
// Bounded price menu (stored as given and shown on the profile).
if (!is_string($priceMenuJson) || strlen($priceMenuJson) > 4000 || count((array)($payload['priceMenu'] ?? [])) > 20) {
    json_response(['status' => 'error', 'message' => 'Fiyat listesi en fazla 20 kalem olabilir.'], 400);
}
if ($rawHandle !== '' && strlen($rawHandle) < 2) {
    json_response(['status' => 'error', 'message' => 'Kullanıcı adı en az 2 karakter olmalı.'], 400);
}
enforce_waf_rate_limit('pro_showcase', 30, 3600);

// K4: the handle is unique and also a key of the upsert below, so another
// pro's handle used to overwrite THEIR row. An existing profile is updated
// by user_id only (handle unchanged here); a new one must pick a free handle.
$pdo = db();
$own = $pdo->prepare('SELECT handle FROM pro_social_profiles WHERE user_id = :u');
$own->execute([':u' => $user['id']]);
$ownHandle = $own->fetchColumn();
if (is_string($ownHandle)) {
    $pdo->prepare('UPDATE pro_social_profiles SET profession_title = :title, cluster_code = :cluster, city = :city,
            district = :district, availability_mode = :mode, open_hour = :open_h, close_hour = :close_h,
            price_menu_json = :prices, updated_at = NOW() WHERE user_id = :uid')
        ->execute([
            ':uid' => $user['id'], ':title' => mb_substr($professionTitle, 0, 140), ':cluster' => mb_substr($clusterCode, 0, 40),
            ':city' => mb_substr($city, 0, 80), ':district' => mb_substr($district, 0, 80), ':mode' => $availabilityMode,
            ':open_h' => $openHour, ':close_h' => $closeHour, ':prices' => $priceMenuJson,
        ]);
    user_handle_sync($pdo, (int)$user['id'], $ownHandle, mb_substr($city, 0, 80));
    log_security_audit('PRO_SHOWCASE_UPDATED', 'PRO_SOCIAL_PROFILE', (string)$user['id'], ['mode' => $availabilityMode]);
    json_response([
        'status' => 'ok', 'availabilityMode' => $availabilityMode, 'openHour' => $openHour, 'closeHour' => $closeHour,
        'message' => 'Çalışma saatleriniz, açık/kapalı durumunuz ve vitrin fiyat listeniz güncellendi.',
    ]);
}
$newHandle = mb_substr($rawHandle !== '' ? $rawHandle : ('usta_' . $user['id']), 0, 64);
if (user_handle_taken($pdo, $newHandle, (int)$user['id'])) {
    json_response(['status' => 'error', 'message' => 'Bu kullanıcı adı alınmış.'], 409);
}

$stmt = db()->prepare(
    'INSERT INTO pro_social_profiles (
        user_id, handle, profession_title, cluster_code, city, district,
        availability_mode, open_hour, close_hour, price_menu_json, updated_at
     ) VALUES (
        :uid, :handle, :title, :cluster, :city, :district,
        :mode, :open_h, :close_h, :prices, NOW()
     )'
);
try {
$stmt->execute([
    ':uid'      => $user['id'],
    ':handle'   => $newHandle,
    ':title'    => mb_substr($professionTitle, 0, 140),
    ':cluster'  => mb_substr($clusterCode, 0, 40),
    ':city'     => mb_substr($city, 0, 80),
    ':district' => mb_substr($district, 0, 80),
    ':mode'     => $availabilityMode,
    ':open_h'   => $openHour,
    ':close_h'  => $closeHour,
    ':prices'   => $priceMenuJson,
]);
} catch (PDOException $dup) {
    if ($dup->getCode() === '23000') {
        json_response(['status' => 'error', 'message' => 'Bu kullanıcı adı alınmış.'], 409);
    }
    throw $dup;
}
user_handle_sync($pdo, (int)$user['id'], $newHandle, mb_substr($city, 0, 80));

log_security_audit('PRO_SHOWCASE_UPDATED', 'PRO_SOCIAL_PROFILE', (string)$user['id'], ['mode' => $availabilityMode]);

json_response([
    'status'           => 'ok',
    'availabilityMode' => $availabilityMode,
    'openHour'         => $openHour,
    'closeHour'        => $closeHour,
    'message'          => 'Çalışma saatleriniz, açık/kapalı durumunuz ve vitrin fiyat listeniz güncellendi.',
]);
