<?php
declare(strict_types=1);

/**
 * Live gift catalog (includes/live_gifts.php) and the send guard:
 *  - every profession cluster has a full ladder of gifts, cheapest first;
 *  - universal gifts work on any stream, cluster gifts only on their cluster;
 *  - the send endpoint stays closed (503) until a coin wallet debits the sender,
 *    so no gift can credit a streamer with money nobody paid.
 *
 * Run: php tests/php/live_gifts_test.php
 */

require_once __DIR__ . '/../../includes/live_gifts.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$clusters = ['HOME_TECH', 'AUTO_LOGISTICS', 'DIGITAL_AI', 'EVENTS_MEDIA', 'ARTS_CREATIVE', 'PERSONAL_WELLNESS', 'EDUCATION_CONSULT'];
foreach ($clusters as $c) {
    $g = live_gifts_for_cluster($c);
    $own = array_filter($g, static fn(array $x): bool => $x['cluster'] === $c);
    check("$c has 4 own gifts", count($own) === 4);
    check("$c also offers the universal gifts", count($g) === count($own) + count(live_gifts_for_cluster('NONE')));
    $coins = array_column($g, 'coins');
    $sorted = $coins;
    sort($sorted);
    check("$c list is cheapest first", $coins === $sorted);
}

check('Altın Piston is the top car-mechanic gift',
    (LIVE_GIFT_CATALOG['GOLDEN_PISTON']['cluster'] ?? '') === 'AUTO_LOGISTICS'
    && (LIVE_GIFT_CATALOG['GOLDEN_PISTON']['tier'] ?? '') === 'LEGEND');
check('every gift has a positive integer price and a known tier', array_reduce(LIVE_GIFT_CATALOG,
    static fn(bool $ok, array $g): bool => $ok && is_int($g['coins']) && $g['coins'] > 0
        && in_array($g['tier'], ['STANDARD', 'PRO', 'LEGEND'], true), true));
check('gift codes fit the ledger column (40)', max(array_map('strlen', array_keys(LIVE_GIFT_CATALOG))) <= 40);

check('universal gift allowed on any stream', live_gift_allowed_on('THANKS', 'EDUCATION_CONSULT'));
check('cluster gift allowed on its own cluster', live_gift_allowed_on('GOLDEN_PISTON', 'AUTO_LOGISTICS'));
check('cluster gift refused on another cluster', !live_gift_allowed_on('GOLDEN_PISTON', 'HOME_TECH'));
check('unknown gift refused', !live_gift_allowed_on('NOPE', 'HOME_TECH'));

// The app's copy (flutter_app/lib/features/live/live_gifts.dart) and icons agree.
$dart = (string)file_get_contents(__DIR__ . '/../../flutter_app/lib/features/live/live_gifts.dart');
preg_match_all("/LiveGift\\('([A-Z0-9_]+)', '([A-Z_]+)', '([^']+)', _([spl]), (\\d+)\\)/u", $dart, $m, PREG_SET_ORDER);
$tierOf = ['s' => 'STANDARD', 'p' => 'PRO', 'l' => 'LEGEND'];
$app = [];
foreach ($m as $r) {
    $app[$r[1]] = ['cluster' => $r[2], 'title' => $r[3], 'tier' => $tierOf[$r[4]], 'coins' => (int)$r[5]];
}
check('app gift catalog matches the server one', $app == LIVE_GIFT_CATALOG);
check('every gift has an icon file', array_reduce(array_keys(LIVE_GIFT_CATALOG), static fn(bool $ok, string $c): bool =>
    $ok && is_file(__DIR__ . '/../../flutter_app/assets/gifts/' . strtolower($c) . '.svg'), true));

check('sending stays closed without a coin wallet', live_gifts_sending_enabled() === false);
$src = (string)file_get_contents(__DIR__ . '/../../api/live_stream_gift.php');
check('endpoint checks the guard before writing to the ledger',
    ($p = strpos($src, 'live_gifts_sending_enabled()')) !== false
    && $p < (int)strpos($src, 'INSERT INTO live_gift_transactions'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
