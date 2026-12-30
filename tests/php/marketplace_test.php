<?php
declare(strict_types=1);

// Run: php tests/php/marketplace_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/marketplace.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- marketplace_sort_code ---------------------------------------------------
check('TRENDING kept', marketplace_sort_code('TRENDING') === 'TRENDING');
check('PRICE_ASC kept', marketplace_sort_code('PRICE_ASC') === 'PRICE_ASC');
check('FASTEST_ETA kept', marketplace_sort_code('FASTEST_ETA') === 'FASTEST_ETA');
check('RATING_DESC kept', marketplace_sort_code('RATING_DESC') === 'RATING_DESC');
check('PRICE alias', marketplace_sort_code('PRICE') === 'PRICE_ASC');
check('RESPONSE_TIME alias', marketplace_sort_code('RESPONSE_TIME') === 'FASTEST_ETA');
check('RATING alias', marketplace_sort_code('RATING') === 'RATING_DESC');
check('lower case + spaces normalised', marketplace_sort_code('  price_asc ') === 'PRICE_ASC');
check('PRICE_DESC kept', marketplace_sort_code('PRICE_DESC') === 'PRICE_DESC');
check('MOST_HIRED kept', marketplace_sort_code('MOST_HIRED') === 'MOST_HIRED');
check('NEWEST kept', marketplace_sort_code('newest') === 'NEWEST');
check('MOST_LIKED kept', marketplace_sort_code('MOST_LIKED') === 'MOST_LIKED');
check('eight canonical codes', count(MARKETPLACE_SORT_CODES) === 8);
check('unknown falls back to trending', marketplace_sort_code('DISTANCE_ASC') === 'TRENDING');
check('empty falls back to trending', marketplace_sort_code('') === 'TRENDING');
check('null falls back to trending', marketplace_sort_code(null) === 'TRENDING');
check('injection attempt falls back to trending', marketplace_sort_code('1; DROP TABLE talent_posts') === 'TRENDING');

// --- marketplace_sort_sql: every code ----------------------------------------
foreach (MARKETPLACE_SORT_CODES as $code) {
    $sql = marketplace_sort_sql($code);
    check("$code sql starts with ORDER BY", str_starts_with($sql, ' ORDER BY '));
    check("$code sql has no LIMIT", !str_contains($sql, 'LIMIT'));
    check("$code sql has no placeholders", !str_contains($sql, ':'));
}
check('PRICE_ASC orders by price ascending', str_contains(marketplace_sort_sql('PRICE_ASC'), 't.starting_price_kurus ASC'));
check('FASTEST_ETA orders by response time ascending', str_contains(marketplace_sort_sql('FASTEST_ETA'), 'p.response_time_minutes, 15) ASC'));
check('RATING_DESC orders by rating_avg descending', str_contains(marketplace_sort_sql('RATING_DESC'), 'p.rating_avg, 0) DESC'));
check('RATING_DESC breaks ties on rating_count', str_contains(marketplace_sort_sql('RATING_DESC'), 'p.rating_count, 0) DESC'));
check('TRENDING orders by trending_score then likes', marketplace_sort_sql('TRENDING') === ' ORDER BY t.trending_score DESC, t.likes_count DESC');
check('PRICE_DESC orders by price descending', str_contains(marketplace_sort_sql('PRICE_DESC'), 't.starting_price_kurus DESC'));
check('MOST_HIRED orders by work requests', str_contains(marketplace_sort_sql('MOST_HIRED'), 't.work_requests_count DESC'));
check('NEWEST orders by created_at then id', marketplace_sort_sql('NEWEST') === ' ORDER BY t.created_at DESC, t.id DESC');
check('MOST_LIKED orders by likes', str_contains(marketplace_sort_sql('MOST_LIKED'), 't.likes_count DESC'));

// --- work mode / media type / min-int filters -----------------------------------
check('work mode normalised', marketplace_work_mode(' remote ') === 'REMOTE');
check('unknown work mode → null', marketplace_work_mode('TELEPATHY') === null && marketplace_work_mode(null) === null);
check('ONSITE request also matches HYBRID pros', marketplace_work_mode_sql('ONSITE') === ' AND COALESCE(p.work_mode, "ONSITE") IN ("ONSITE", "HYBRID")');
check('REMOTE request also matches HYBRID pros', str_contains(marketplace_work_mode_sql('REMOTE'), 'IN ("REMOTE", "HYBRID")'));
check('WORKSHOP is exact', marketplace_work_mode_sql('WORKSHOP') === ' AND p.work_mode = "WORKSHOP"');
check('null work mode adds nothing', marketplace_work_mode_sql(null) === '');
check('work mode sql has no placeholders', !str_contains(marketplace_work_mode_sql('HYBRID'), ':'));
check('media type normalised', marketplace_media_type('photo') === 'PHOTO' && marketplace_media_type('gif') === null);
check('min int absent/zero/text → null', marketplace_min_int(null, 10) === null && marketplace_min_int('0', 10) === null && marketplace_min_int('x', 10) === null);
check('min int floored and clamped', marketplace_min_int('5.9', 10) === 5 && marketplace_min_int('999', 10) === 10);
// --- ranked (quality score) ---
foreach (MARKETPLACE_SORT_CODES as $code) {
    if ($code === MARKETPLACE_SORT_NEWEST) {
        continue;
    }
    $plain = marketplace_sort_sql($code);
    $ranked = marketplace_sort_sql($code, true);
    check("ranked $code keeps what the user sorted by first", $code === MARKETPLACE_SORT_TRENDING
        || explode(',', $plain)[0] === explode(',', $ranked)[0]);
    check("ranked $code uses rank_score before trending_score", str_contains($ranked, 't.rank_score DESC, t.trending_score DESC'));
    check("unranked $code never mentions rank_score", !str_contains($plain, 'rank_score'));
}
check('ranked TRENDING leads with the quality score', marketplace_sort_sql('TRENDING', true) === ' ORDER BY t.rank_score DESC, t.trending_score DESC, t.likes_count DESC');
check('NEWEST is the same either way', marketplace_sort_sql('NEWEST', true) === marketplace_sort_sql('NEWEST'));
check('unranked default is unchanged', marketplace_sort_sql('TRENDING') === ' ORDER BY t.trending_score DESC, t.likes_count DESC');
check('unknown code sorts like trending', marketplace_sort_sql('WHATEVER') === marketplace_sort_sql('TRENDING'));
check('PRICE alias sorts like PRICE_ASC', marketplace_sort_sql('PRICE') === marketplace_sort_sql('PRICE_ASC'));
check('RESPONSE_TIME alias sorts like FASTEST_ETA', marketplace_sort_sql('RESPONSE_TIME') === marketplace_sort_sql('FASTEST_ETA'));
check('sort sql uses no single quotes', !str_contains(implode('', array_map('marketplace_sort_sql', MARKETPLACE_SORT_CODES)), "'"));

// --- marketplace_min_rating --------------------------------------------------
check('absent → null', marketplace_min_rating(null) === null);
check('empty → null', marketplace_min_rating('') === null);
check('zero → null (no filter)', marketplace_min_rating('0') === null);
check('negative → null', marketplace_min_rating('-1') === null);
check('non-numeric → null', marketplace_min_rating('dört') === null);
check('4 parsed', marketplace_min_rating('4') === 4.0);
check('4.5 parsed', marketplace_min_rating('4.5') === 4.5);
check('Turkish decimal comma parsed', marketplace_min_rating('4,5') === 4.5);
check('clamped to 5', marketplace_min_rating('9') === 5.0);
check('float input accepted', marketplace_min_rating(3.5) === 3.5);

// --- marketplace_query_sql ---------------------------------------------------
[$sql, $params] = marketplace_query_sql('');
check('empty query adds nothing', $sql === '' && $params === []);
[$sql, $params] = marketplace_query_sql(' pano ');
check('query sql uses six distinct placeholders', substr_count($sql, ':q1') === 1 && substr_count($sql, ':q2') === 1 && substr_count($sql, ':q3') === 1 && substr_count($sql, ':q6') === 1);
check('no placeholder bound twice', !str_contains($sql, ':q ') && !str_contains($sql, ':q)'));
check('params match placeholders', array_keys($params) === [':q1', ':q2', ':q3', ':q4', ':q5', ':q6']);
check('params wrapped in % and trimmed', $params[':q1'] === '%pano%' && $params[':q2'] === '%pano%' && $params[':q6'] === '%pano%');
check('query sql searches title, description and handle', str_contains($sql, 't.skill_title LIKE') && str_contains($sql, 't.description LIKE') && str_contains($sql, 't.pro_handle LIKE'));
check('query sql also searches profession, city and district', str_contains($sql, 'p.profession_title LIKE :q4') && str_contains($sql, 'p.city LIKE :q5') && str_contains($sql, 'p.district LIKE :q6'));
check('LIKE wildcards typed by the user are escaped', marketplace_like('100%_a\\b') === '%100\\%\\_a\\\\b%');
check('query params escape wildcards', marketplace_query_sql('50%')[1][':q1'] === '%50\\%%');

// --- marketplace_is_open_now ---------------------------------------------------
check('OPEN is open', marketplace_is_open_now('OPEN', 8, 20, 3));
check('24/7 is open', marketplace_is_open_now('ON_DUTY_24_7', 8, 20, 3));
check('CLOSED is closed', !marketplace_is_open_now('CLOSED', 8, 20, 12));
check('AUTO open inside hours', marketplace_is_open_now('AUTO', 8, 20, 8) && marketplace_is_open_now('AUTO', 8, 20, 19));
check('AUTO closed at close_hour and before open', !marketplace_is_open_now('AUTO', 8, 20, 20) && !marketplace_is_open_now('AUTO', 8, 20, 7));
check('unknown mode (no profile) is closed', !marketplace_is_open_now(null, 8, 20, 12));
check('TRT hour is UTC+3', marketplace_hour_trt(0) === 3 && marketplace_hour_trt(22 * 3600) === 1);

// --- marketplace_service_sql ---------------------------------------------------
[$sql, $params] = marketplace_service_sql('');
check('empty service adds nothing', $sql === '' && $params === []);
[$sql, $params] = marketplace_service_sql(' Su  kaçağı tespiti ');
check('service sql uses :s1/:s2 (distinct from :q1..:q3)', substr_count($sql, ':s1') === 1 && substr_count($sql, ':s2') === 1 && !str_contains($sql, ':q'));
check('service params trimmed, collapsed and wrapped', $params === [':s1' => '%Su kaçağı tespiti%', ':s2' => '%Su kaçağı tespiti%']);
check('service sql does not match the handle', !str_contains($sql, 'pro_handle'));
[$sqlQ, $paramsQ] = marketplace_query_sql('pano');
check('query + service can share one statement', array_intersect_key($paramsQ, $params) === []);

// --- marketplace_text_filter -------------------------------------------------
check('text filter trims and collapses', marketplace_text_filter("  Boya &   Badana ") === 'Boya & Badana');
check('ALL means no filter', marketplace_text_filter('all') === '' && marketplace_text_filter('ALL') === '');
check('text filter cut at 80 chars', mb_strlen(marketplace_text_filter(str_repeat('a', 200))) === 80);
check('null text filter is empty', marketplace_text_filter(null) === '');

// --- marketplace_price_kurus / range -------------------------------------------
check('price absent → null', marketplace_price_kurus(null) === null);
check('price empty → null', marketplace_price_kurus('') === null);
check('price zero → null', marketplace_price_kurus('0') === null);
check('price negative → null', marketplace_price_kurus('-5') === null);
check('price text → null', marketplace_price_kurus('abc') === null);
check('2500 TL → 250000 kuruş', marketplace_price_kurus('2500') === 250000);
check('thousands dot accepted', marketplace_price_kurus('2.500') === 250000);
check('decimal comma accepted', marketplace_price_kurus('2500,50') === 250050);
check('thousands dot + decimal comma', marketplace_price_kurus('12.500,75') === 1250075);
check('decimal point accepted', marketplace_price_kurus('99.99') === 9999);
check('float input accepted', marketplace_price_kurus(15.5) === 1550);
check('range both set', marketplace_price_range('500', '2000') === [50000, 200000]);
check('reversed range swapped (typo, not empty)', marketplace_price_range('3000', '100') === [10000, 300000]);
check('range with one end open', marketplace_price_range(null, '500') === [null, 50000] && marketplace_price_range('500', '') === [50000, null]);

// --- marketplace_max_response_minutes --------------------------------------------
check('response absent → null', marketplace_max_response_minutes(null) === null);
check('response zero → null', marketplace_max_response_minutes('0') === null);
check('response text → null', marketplace_max_response_minutes('hızlı') === null);
check('response 60 kept', marketplace_max_response_minutes('60') === 60);
check('response fraction floored', marketplace_max_response_minutes('15.9') === 15);
check('response clamped to a week', marketplace_max_response_minutes('999999') === MARKETPLACE_MAX_RESPONSE_MINUTES);

// --- marketplace_open_now_sql --------------------------------------------------
$open = marketplace_open_now_sql();
check('open-now sql has no placeholders', !str_contains($open, ':'));
check('open-now keeps OPEN and 24/7', str_contains($open, 'p.availability_mode IN ("OPEN", "ON_DUTY_24_7")'));
check('open-now counts AUTO inside its hours (TRT = UTC+3)', str_contains($open, 'p.availability_mode = "AUTO"') && str_contains($open, 'HOUR(UTC_TIMESTAMP()) + 3') && str_contains($open, '>= p.open_hour') && str_contains($open, '< p.close_hour'));

// --- api/search_marketplace.php wiring (source) ----------------------------------
$api = (string)file_get_contents(__DIR__ . '/../../api/search_marketplace.php');
check('profession filter bound to profession_title', str_contains($api, "service_category_sql('p.profession_title')"));
check('district needs its city', str_contains($api, "\$district    = \$city === '' ? '' : marketplace_text_filter(\$_GET['district'] ?? '');") && str_contains($api, 'p.district = :district'));
check('service filter wired', str_contains($api, 'marketplace_service_sql($service)'));
check('price range both ends', str_contains($api, 't.starting_price_kurus >= :min_kurus') && str_contains($api, 't.starting_price_kurus <= :max_kurus'));
check('response-time filter wired', str_contains($api, 'COALESCE(p.response_time_minutes, 15) <= :max_response'));
check('7/24 filter wired', str_contains($api, '$onlyDuty') && str_contains($api, 'p.availability_mode = "ON_DUTY_24_7"'));
check('open-now uses the helper', str_contains($api, 'marketplace_open_now_sql()'));
check('response carries professionTitle', str_contains($api, "'professionTitle'     => e((string)(\$row['profession_title'] ?? ''))"));
check('response carries isOpenNow from the shared rule', str_contains($api, "'isOpenNow'           => marketplace_is_open_now("));
check('no invented response time', str_contains($api, "(int)(\$row['response_time_minutes'] ?? 0)"));
check('work mode filter wired', str_contains($api, 'marketplace_work_mode_sql($workMode)'));
check('warranty, reviews, hires filters wired', str_contains($api, 'COALESCE(p.warranty_months, 0) >= :min_warranty') && str_contains($api, 'COALESCE(p.rating_count, 0) >= :min_reviews') && str_contains($api, 't.work_requests_count >= :min_hires'));
check('media type and join-date filters wired', str_contains($api, 't.media_type = :media_type') && str_contains($api, 'uf.created_at >= DATE_SUB(UTC_TIMESTAMP(), INTERVAL :joined_days DAY)'));
check('response carries workMode, warrantyMonths, mediaType', str_contains($api, "'workMode'") && str_contains($api, "'warrantyMonths'      => (int)(\$row['warranty_months'] ?? 0)") && str_contains($api, "'mediaType'"));
check('no invented city/district defaults', !str_contains($api, "?? 'İstanbul'") && !str_contains($api, "?? 'Kadıköy'"));
check('response carries proName and avatarUrl', str_contains($api, "'proName'") && str_contains($api, "'avatarUrl'") && str_contains($api, 'uf.full_name, uf.avatar_path'));
check('pagination bounds limit/offset and returns hasMore/nextOffset',
    str_contains($api, 'max(1, min(50, (int)($_GET[\'limit\'] ?? 50)))')
    && str_contains($api, 'max(0, min(5000, (int)($_GET[\'offset\'] ?? 0)))')
    && str_contains($api, "'hasMore'")
    && str_contains($api, "'nextOffset'"));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
