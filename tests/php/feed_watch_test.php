<?php
declare(strict_types=1);

// Run: php tests/php/feed_watch_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/feed-rank.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- clamp ---
check('a normal watch passes through', feed_watch_clamp(4200) === 4200);
check('numeric strings are accepted', feed_watch_clamp('4200') === 4200);
check('a swipe past is not a watch', feed_watch_clamp(FEED_WATCH_MIN_MS - 1) === null && feed_watch_clamp(0) === null);
check('nothing above the cap is believed', feed_watch_clamp(99999999) === FEED_WATCH_MAX_MS);
check('garbage is rejected', feed_watch_clamp(null) === null && feed_watch_clamp('12abc') === null && feed_watch_clamp(-5000) === null
    && feed_watch_clamp(3.5) === null && feed_watch_clamp([5000]) === null && feed_watch_clamp('99999999999') === null);

// --- completed ---
check('90% of the video is complete', feed_watch_completed(9000, 10000, false) === true);
check('89% is not', feed_watch_completed(8900, 10000, false) === false);
check('looping past the end is complete', feed_watch_completed(25000, 10000, false) === true);
check('unknown length falls back to time on screen', feed_watch_completed(FEED_WATCH_FALLBACK_COMPLETE_MS, null, false) === true
    && feed_watch_completed(FEED_WATCH_FALLBACK_COMPLETE_MS - 1, 0, false) === false);
check('a photo post uses the fallback even with a stray duration', feed_watch_completed(5000, 60000, true) === true
    && feed_watch_completed(2000, 1000, true) === false);

// --- completion factor in the score ---
check('no watch data is neutral', abs(feed_rank_completion(0, 0) - 1.0) < 1e-9);
check('more finishers than usual lifts', feed_rank_completion(100, 80) > 1.0);
check('fewer than usual lowers', feed_rank_completion(100, 5) < 1.0);
check('two watches barely move it', abs(feed_rank_completion(2, 2) - 1.0) < 0.05);
check('bounded to roughly +/-20%', feed_rank_completion(100000, 100000) < 1.22 && feed_rank_completion(100000, 0) > 0.9);
check('completions never exceed watches', feed_rank_completion(10, 50) === feed_rank_completion(10, 10));
$base = ['likes' => 20, 'comments' => 4, 'saves' => 3, 'requests' => 1, 'views' => 400, 'age_seconds' => 5 * 3600];
check('a score without watch data is unchanged by the new factor', feed_rank_score($base) === feed_rank_score($base + ['watches' => 0, 'completions' => 0]));
check('a post people finish outranks the same post people abandon',
    feed_rank_score($base + ['watches' => 300, 'completions' => 240]) > feed_rank_score($base + ['watches' => 300, 'completions' => 15]));
// A quote request must still matter more than watch time.
check('watch time cannot outweigh quote requests', feed_rank_score(['requests' => 6] + $base + ['watches' => 300, 'completions' => 15])
    > feed_rank_score($base + ['watches' => 300, 'completions' => 300]));

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
