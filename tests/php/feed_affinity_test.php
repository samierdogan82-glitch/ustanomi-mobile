<?php
declare(strict_types=1);

// Run: php tests/php/feed_affinity_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/feed-affinity.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}
$ev = static fn(string $c, float $w, float $age = 0): array => ['cluster' => $c, 'weight' => $w, 'age_days' => $age];

// --- flag ---
putenv('USTANOMI_FEED_RANK');
putenv('USTANOMI_FEED_PERSONAL');
check('off by default', feed_personal_enabled() === false);
putenv('USTANOMI_FEED_PERSONAL=1');
check('personal alone is not enough', feed_personal_enabled() === false);
putenv('USTANOMI_FEED_RANK=1');
check('on with both flags', feed_personal_enabled() === true);
putenv('USTANOMI_FEED_RANK');
putenv('USTANOMI_FEED_PERSONAL');

// --- decay ---
check('today counts fully', abs(feed_affinity_decay(0) - 1.0) < 1e-9);
check('one half-life halves', abs(feed_affinity_decay(FEED_AFFINITY_HALF_LIFE_DAYS) - 0.5) < 1e-9);
check('negative age is treated as today', feed_affinity_decay(-3) === 1.0);

// --- from events ---
check('no events, no interests', feed_affinity_from_events([]) === []);
$a = feed_affinity_from_events([$ev('HOME_TECH', FEED_AFFINITY_W_LIKE), $ev('HOME_TECH', FEED_AFFINITY_W_SAVE), $ev('DIGITAL_AI', FEED_AFFINITY_W_VIEW)]);
check('strongest cluster is 1.0 and first', array_key_first($a) === 'HOME_TECH' && $a['HOME_TECH'] === 1.0);
check('others are a share of it', abs($a['DIGITAL_AI'] - round(0.2 / 3.0, 4)) < 1e-9);
check('one quote request outweighs many views', array_key_first(feed_affinity_from_events(
    array_merge(array_fill(0, 20, $ev('EVENTS_MEDIA', FEED_AFFINITY_W_VIEW)), [$ev('HOME_TECH', FEED_AFFINITY_W_REQUEST)])
)) === 'HOME_TECH');
check('old interest fades behind a recent one', array_key_first(feed_affinity_from_events(
    [$ev('EVENTS_MEDIA', FEED_AFFINITY_W_SAVE, 28), $ev('HOME_TECH', FEED_AFFINITY_W_LIKE, 0)]
)) === 'HOME_TECH');
check('noise below the floor is dropped', !array_key_exists('X', feed_affinity_from_events([$ev('HOME_TECH', 100), $ev('X', 1)])));
check('blank clusters and zero weights are ignored; a cluster that nets negative is dropped', feed_affinity_from_events([$ev('', 5), $ev('A', 0), $ev('B', -2)]) === []);
$neg = feed_affinity_from_events([$ev('HOME', FEED_AFFINITY_W_SAVE), $ev('AUTO', FEED_AFFINITY_W_LIKE), $ev('AUTO', FEED_AFFINITY_W_LIKE), $ev('HOME', -FEED_AFFINITY_W_NOT_INTERESTED)]);
check('"not interested" pulls a cluster below one it used to lead', array_key_first($neg) === 'AUTO' && !isset($neg['HOME']));
check('one "not interested" does not erase a strong interest', isset(feed_affinity_from_events([$ev('HOME', FEED_AFFINITY_W_REQUEST), $ev('HOME', FEED_AFFINITY_W_SAVE), $ev('HOME', -FEED_AFFINITY_W_NOT_INTERESTED)])['HOME']));
check('the filter sql rejects a bad placeholder', (static function (): bool {
    try {
        feed_not_interested_filter_sql("x' OR 1=1");
        return false;
    } catch (InvalidArgumentException) {
        return str_contains(feed_not_interested_filter_sql(':ni'), 'ni.user_id = :ni');
    }
})());
$many = [];
for ($i = 0; $i < 15; $i++) {
    $many[] = $ev("C$i", 10 - $i * 0.1);
}
check('at most ' . FEED_AFFINITY_MAX_CLUSTERS . ' clusters are kept', count(feed_affinity_from_events($many)) === FEED_AFFINITY_MAX_CLUSTERS);
check('scores stay within 0..1', max($a) <= 1.0 && min($a) > 0.0);

// --- city key ---
check('case, spaces and Turkish I do not matter', feed_city_key(' İSTANBUL ') === feed_city_key('istanbul')
    && feed_city_key('IĞDIR') === feed_city_key('ığdır'));
check('different cities differ', feed_city_key('İzmir') !== feed_city_key('İstanbul'));
check('empty city has no key', feed_city_key(null) === '' && feed_city_key('  ') === '');

// --- multiplier ---
check('nothing known changes nothing', feed_personal_multiplier(0, false, false, false) === 1.0);
check('full affinity is the stated gain', abs(feed_personal_multiplier(1, false, false, false) - (1 + FEED_PERSONAL_AFFINITY_GAIN)) < 1e-9);
check('same city helps more than following', feed_personal_multiplier(0, true, false, false) > feed_personal_multiplier(0, false, true, false));
check('seen posts sink below unseen ones even with full affinity elsewhere equal',
    feed_personal_multiplier(1, true, true, true) < feed_personal_multiplier(0, false, false, false));
check('affinity is clamped', feed_personal_multiplier(5, false, false, false) === feed_personal_multiplier(1, false, false, false)
    && feed_personal_multiplier(-1, false, false, false) === 1.0);
// Personal taste re-orders close calls but cannot rescue a far weaker post.
check('taste cannot lift a post past one four times better', 100 * feed_personal_multiplier(1, true, true, false) < 400 * feed_personal_multiplier(0, false, false, false));

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
