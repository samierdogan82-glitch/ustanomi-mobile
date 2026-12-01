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
check('query sql uses three distinct placeholders', substr_count($sql, ':q1') === 1 && substr_count($sql, ':q2') === 1 && substr_count($sql, ':q3') === 1);
check('no placeholder bound twice', !str_contains($sql, ':q ') && !str_contains($sql, ':q)'));
check('params match placeholders', array_keys($params) === [':q1', ':q2', ':q3']);
check('params wrapped in % and trimmed', $params[':q1'] === '%pano%' && $params[':q2'] === '%pano%' && $params[':q3'] === '%pano%');
check('query sql searches title, description and handle', str_contains($sql, 't.skill_title LIKE') && str_contains($sql, 't.description LIKE') && str_contains($sql, 't.pro_handle LIKE'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
