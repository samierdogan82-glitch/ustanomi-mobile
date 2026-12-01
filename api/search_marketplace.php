<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/marketplace.php';

init_secure_session();
if (strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET')) !== 'GET') {
    json_response(['status' => 'error', 'message' => 'Yalnızca GET desteklenir.'], 405);
}

$query       = trim((string)($_GET['q'] ?? ''));
$clusterCode = trim((string)($_GET['cluster'] ?? ''));
$city        = trim((string)($_GET['city'] ?? ''));
$onlyOpen    = ((string)($_GET['onlyOpen'] ?? '0')) === '1';
$onlyKyc     = ((string)($_GET['onlyKyc'] ?? '0')) === '1';
$onlyEfatura = ((string)($_GET['onlyEfatura'] ?? '0')) === '1';
$maxPriceTl  = isset($_GET['maxPriceTl']) ? (float)$_GET['maxPriceTl'] : 0.0;
// TRENDING | PRICE_ASC | FASTEST_ETA | RATING_DESC (PRICE / RESPONSE_TIME kept as aliases).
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

$sql = 'SELECT t.id, t.pro_user_id, t.pro_handle, t.cluster_code, t.skill_title, t.description,
               t.starting_price_kurus, t.likes_count, t.work_requests_count, t.trending_score,
               p.city, p.district, p.availability_mode, p.response_time_minutes,
               p.rating_avg, p.rating_count,
               k.kyc_status, uf.efatura_badge
        FROM talent_posts t
        LEFT JOIN pro_social_profiles p ON p.user_id = t.pro_user_id
        LEFT JOIN user_kyc_identities k ON k.user_id = t.pro_user_id
        LEFT JOIN users uf ON uf.id = t.pro_user_id
        WHERE t.moderation_state = "VISIBLE" AND ' . suspended_author_filter_sql('t.pro_user_id');

$params = [];

// Signed-in viewers never see pros they blocked or who blocked them.
$viewer = (int)($_SESSION['user_id'] ?? 0);
if ($viewer > 0) {
    $sql .= ' AND ' . blocked_filter_sql('t.pro_user_id', ':me');
    $params[':me'] = $viewer;
}

if ($clusterCode !== '' && $clusterCode !== 'ALL') {
    $sql .= ' AND t.cluster_code = :cluster';
    $params[':cluster'] = $clusterCode;
}
if ($city !== '' && $city !== 'ALL') {
    $sql .= ' AND p.city = :city';
    $params[':city'] = $city;
}
if ($onlyOpen) {
    $sql .= ' AND p.availability_mode IN ("OPEN", "ON_DUTY_24_7")';
}
if ($onlyKyc) {
    $sql .= ' AND k.kyc_status IN ("VERIFIED_ALGORITHMIC", "NVİ_KPS_VERIFIED")';
}
if ($onlyEfatura) {
    $sql .= ' AND uf.efatura_badge = 1';
}
if ($maxPriceTl > 0) {
    $sql .= ' AND t.starting_price_kurus <= :max_kurus';
    $params[':max_kurus'] = (int)round($maxPriceTl * 100);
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

$sql .= marketplace_sort_sql($sortBy);
$sql .= ' LIMIT 50';
$stmt = db()->prepare($sql);
$stmt->execute($params);

$results = [];
foreach ($stmt->fetchAll() as $row) {
    $priceTl        = ((int)$row['starting_price_kurus']) / 100;
    $convertedPrice = round($priceTl * $fxRate, 2);
    $results[] = [
        'id'                  => (int)$row['id'],
        'proUserId'           => (int)$row['pro_user_id'],
        'proHandle'           => '@' . e(ltrim((string)$row['pro_handle'], '@')),
        'clusterCode'         => e((string)$row['cluster_code']),
        'skillTitle'          => e((string)$row['skill_title']),
        'description'         => e((string)$row['description']),
        'city'                => e((string)($row['city'] ?? 'İstanbul')),
        'district'            => e((string)($row['district'] ?? 'Kadıköy')),
        'availabilityMode'    => e((string)($row['availability_mode'] ?? 'OPEN')),
        'responseTimeMinutes' => (int)($row['response_time_minutes'] ?? 5),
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
    'status'   => 'ok',
    'currency' => e($currency),
    'count'    => count($results),
    'results'  => $results,
]);
