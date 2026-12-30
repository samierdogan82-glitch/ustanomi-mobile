<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/service-areas.php';
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/marketplace.php';
require_once __DIR__ . '/../includes/feed-rank.php';
require_once __DIR__ . '/../includes/video-upload.php';
require_once __DIR__ . '/../includes/avatar.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'GET') {
    json_response(['status' => 'error', 'message' => 'Yalnızca GET desteklenir.'], 405);
}

$query       = trim((string)($_GET['q'] ?? ''));
$clusterCode = trim((string)($_GET['cluster'] ?? ''));
// Taxonomy below the cluster: the pro's profession title and a service chip
// matched against the post text (core/professions.dart on the app side).
$profession  = marketplace_text_filter($_GET['profession'] ?? '');
$service     = marketplace_text_filter($_GET['service'] ?? '');
$city        = marketplace_text_filter($_GET['city'] ?? '');
$district    = $city === '' ? '' : marketplace_text_filter($_GET['district'] ?? ''); // a district needs its city
$onlyOpen    = ((string)($_GET['onlyOpen'] ?? '0')) === '1';
$onlyDuty    = ((string)($_GET['onlyDuty'] ?? '0')) === '1';
$onlyKyc     = ((string)($_GET['onlyKyc'] ?? '0')) === '1';
$onlyEfatura = ((string)($_GET['onlyEfatura'] ?? '0')) === '1';
[$minKurus, $maxKurus] = marketplace_price_range($_GET['minPriceTl'] ?? null, $_GET['maxPriceTl'] ?? null);
$maxResponse = marketplace_max_response_minutes($_GET['maxResponseMinutes'] ?? null);
// Work delivery, warranty, track record, post media and how recently the pro joined.
$workMode    = marketplace_work_mode($_GET['workMode'] ?? null);
$minWarranty = marketplace_min_int($_GET['minWarrantyMonths'] ?? null, MARKETPLACE_MAX_WARRANTY_MONTHS);
$minReviews  = marketplace_min_int($_GET['minRatingCount'] ?? null, MARKETPLACE_MAX_COUNT_FILTER);
$minHires    = marketplace_min_int($_GET['minHires'] ?? null, MARKETPLACE_MAX_COUNT_FILTER);
$mediaType   = marketplace_media_type($_GET['mediaType'] ?? null);
$joinedDays  = marketplace_min_int($_GET['joinedWithinDays'] ?? null, MARKETPLACE_MAX_JOINED_DAYS);
// See MARKETPLACE_SORT_CODES (PRICE / RESPONSE_TIME kept as aliases).
$sortBy      = marketplace_sort_code($_GET['sortBy'] ?? 'TRENDING');
$minRating   = marketplace_min_rating($_GET['minRating'] ?? null); // null = no filter, else 0..5
$currency    = strtoupper(trim((string)($_GET['currency'] ?? 'TRY')));

$fxRates = [
    'TRY' => 1.0,
    'USD' => 0.029,
    'EUR' => 0.027,
    'GBP' => 0.023,
];
$fxRate = $fxRates[$currency] ?? 1.0;

$sql = 'SELECT t.id, t.author_user_id, t.pro_handle, t.cluster_code, t.media_type, t.poster_filename, t.skill_title, t.description,
               t.starting_price_kurus, t.likes_count, t.work_requests_count, t.trending_score, t.created_at,
               p.city, p.district, p.profession_title, p.work_mode, p.warranty_months,
               p.availability_mode, p.open_hour, p.close_hour, p.response_time_minutes,
               p.rating_avg, p.rating_count,
               k.kyc_status, uf.efatura_badge, uf.full_name, uf.avatar_path, uf.created_at AS joined_at
        FROM talent_posts t
        LEFT JOIN pro_social_profiles p ON p.user_id = t.author_user_id
        LEFT JOIN user_kyc_identities k ON k.user_id = t.author_user_id
        LEFT JOIN users uf ON uf.id = t.author_user_id
        WHERE t.moderation_state = "VISIBLE" AND ' . suspended_author_filter_sql('t.author_user_id');

$params = [];

// Signed-in viewers never see pros they blocked or who blocked them.
$viewer = (int)($_SESSION['user_id'] ?? 0);
if ($viewer > 0) {
    $sql .= ' AND ' . blocked_filter_sql('t.author_user_id', ':me');
    $params[':me'] = $viewer;
}

if ($clusterCode !== '' && $clusterCode !== 'ALL') {
    $sql .= ' AND t.cluster_code = :cluster';
    $params[':cluster'] = $clusterCode;
}
if ($profession !== '') {
    $sql .= ' AND ' . service_category_sql('p.profession_title') . ' = :profession';
    $params[':profession'] = service_category($profession);
}
if ($city !== '') {
    $sql .= ' AND p.city = :city';
    $params[':city'] = $city;
}
if ($district !== '') {
    $sql .= ' AND (p.district = :district OR JSON_CONTAINS(p.service_districts, JSON_QUOTE(:served)))';
    $params[':district'] = $params[':served'] = $district;
}
if ($onlyOpen) {
    // AUTO profiles count as open inside their hours (includes/marketplace.php).
    $sql .= marketplace_open_now_sql();
}
if ($onlyDuty) {
    $sql .= ' AND p.availability_mode = "ON_DUTY_24_7"';
}
if ($onlyKyc) {
    $sql .= ' AND k.kyc_status IN ("VERIFIED_ALGORITHMIC", "NVİ_KPS_VERIFIED")';
}
if ($onlyEfatura) {
    $sql .= ' AND uf.efatura_badge = 1';
}
if ($minKurus !== null) {
    $sql .= ' AND t.starting_price_kurus >= :min_kurus';
    $params[':min_kurus'] = $minKurus;
}
if ($maxKurus !== null) {
    $sql .= ' AND t.starting_price_kurus <= :max_kurus';
    $params[':max_kurus'] = $maxKurus;
}
if ($maxResponse !== null) {
    $sql .= ' AND COALESCE(p.response_time_minutes, 15) <= :max_response';
    $params[':max_response'] = $maxResponse;
}
$sql .= marketplace_work_mode_sql($workMode);
if ($minWarranty !== null) {
    $sql .= ' AND COALESCE(p.warranty_months, 0) >= :min_warranty';
    $params[':min_warranty'] = $minWarranty;
}
if ($minReviews !== null) {
    $sql .= ' AND COALESCE(p.rating_count, 0) >= :min_reviews';
    $params[':min_reviews'] = $minReviews;
}
if ($minHires !== null) {
    $sql .= ' AND t.work_requests_count >= :min_hires';
    $params[':min_hires'] = $minHires;
}
if ($mediaType !== null) {
    $sql .= ' AND t.media_type = :media_type';
    $params[':media_type'] = $mediaType;
}
if ($joinedDays !== null) {
    $sql .= ' AND uf.created_at >= DATE_SUB(UTC_TIMESTAMP(), INTERVAL :joined_days DAY)';
    $params[':joined_days'] = $joinedDays;
}
if ($minRating !== null) {
    // rating_avg is 0 until the first visible review, so unrated pros drop out here.
    $sql .= ' AND p.rating_avg >= :min_rating';
    $params[':min_rating'] = $minRating;
}
if ($query !== '') {
    // :q1/:q2/:q3 — a single name bound three times fails with ATTR_EMULATE_PREPARES=false.
    [$querySql, $queryParams] = marketplace_query_sql($query);
    $sql .= $querySql;
    $params += $queryParams;
}
if ($service !== '') {
    [$serviceSql, $serviceParams] = marketplace_service_sql($service);
    $sql .= $serviceSql;
    $params += $serviceParams;
}

$limit  = max(1, min(50, (int)($_GET['limit'] ?? 50)));
$offset = max(0, min(5000, (int)($_GET['offset'] ?? 0)));

// Quality score (USTANOMI_FEED_RANK=1). Scores are refreshed by the feed
// request or the cron worker, never here: explore adds no extra load.
$sql .= marketplace_sort_sql($sortBy, feed_rank_enabled());
$sql .= ' LIMIT ' . ($limit + 1) . ' OFFSET ' . $offset;
$stmt = db()->prepare($sql);
$stmt->execute($params);

$rows    = $stmt->fetchAll();
$hasMore = count($rows) > $limit;
if ($hasMore) {
    array_pop($rows);
}

$results = [];
$hourTrt = marketplace_hour_trt();
foreach ($rows as $row) {
    $priceTl        = ((int)$row['starting_price_kurus']) / 100;
    $convertedPrice = round($priceTl * $fxRate, 2);
    $rawName        = trim((string)($row['full_name'] ?? ''));
    $results[] = [
        'id'                  => (int)$row['id'],
        'proUserId'           => (int)$row['author_user_id'],
        'proName'             => e($rawName !== '' ? $rawName : ltrim((string)$row['pro_handle'], '@')),
        'proHandle'           => '@' . e(ltrim((string)$row['pro_handle'], '@')),
        'avatarUrl'           => avatar_public_url($row['avatar_path'] !== null ? (string)$row['avatar_path'] : null),
        'clusterCode'         => e((string)$row['cluster_code']),
        'skillTitle'          => e((string)$row['skill_title']),
        'description'         => e((string)$row['description']),
        // '' when the pro never set it (no invented defaults for the area filters).
        'city'                => e((string)($row['city'] ?? '')),
        'district'            => e((string)($row['district'] ?? '')),
        'professionTitle'     => e((string)($row['profession_title'] ?? '')),
        'workMode'            => in_array($row['work_mode'] ?? null, MARKETPLACE_WORK_MODES, true) ? (string)$row['work_mode'] : 'ONSITE',
        'warrantyMonths'      => (int)($row['warranty_months'] ?? 0),
        'mediaType'           => e((string)($row['media_type'] ?? 'VIDEO')),
        'posterUrl'           => showcase_poster_url($row['poster_filename'] !== null ? (string)$row['poster_filename'] : null),
        'createdAt'           => e((string)$row['created_at']),
        'joinedAt'            => e((string)($row['joined_at'] ?? '')),
        'availabilityMode'    => e((string)($row['availability_mode'] ?? 'OPEN')),
        // AUTO profiles are open inside their hours; the app shows this flag,
        // not a guess from the mode alone.
        'isOpenNow'           => marketplace_is_open_now(
            isset($row['availability_mode']) ? (string)$row['availability_mode'] : null,
            (int)($row['open_hour'] ?? 8),
            (int)($row['close_hour'] ?? 20),
            $hourTrt
        ),
        // 0 = unknown (no profile yet); the app hides the response-time hint then.
        'responseTimeMinutes' => (int)($row['response_time_minutes'] ?? 0),
        // Only a verified status earns the badge (not PENDING_REVIEW / REJECTED / SUSPENDED).
        'isKycVerified'       => in_array($row['kyc_status'] ?? null, ['VERIFIED_ALGORITHMIC', 'NVİ_KPS_VERIFIED'], true),
        'hasEfatura'          => (int)($row['efatura_badge'] ?? 0) === 1,
        'ratingAvg'           => round((float)($row['rating_avg'] ?? 0), 2),
        'ratingCount'         => (int)($row['rating_count'] ?? 0),
        'priceTl'             => round($priceTl, 2),
        'displayPrice'        => $convertedPrice,
        'displayCurrency'     => e($currency),
        'likesCount'          => (int)$row['likes_count'],
        'workRequestsCount'   => (int)$row['work_requests_count'],
        'trendingScore'       => (int)$row['trending_score'],
    ];
}

json_response([
    'status'     => 'ok',
    'currency'   => e($currency),
    'count'      => count($results),
    'hasMore'    => $hasMore,
    'nextOffset' => $hasMore ? ($offset + $limit) : null,
    'results'    => $results,
]);
