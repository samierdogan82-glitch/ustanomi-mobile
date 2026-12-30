<?php
declare(strict_types=1);

// Run: php tests/php/feed_stats_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/feed-stats.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

check('per thousand', feed_stats_per_thousand(12, 4000) === 3.0 && feed_stats_per_thousand(1, 3) === 333.3);
check('no views: no rate rather than a made-up zero', feed_stats_per_thousand(5, 0) === null);
check('completion percent', feed_stats_completion_pct(30, 120) === 25.0);
check('no watches: no percent', feed_stats_completion_pct(0, 0) === null);
check('completions never exceed watches', feed_stats_completion_pct(50, 10) === 100.0);

$days = feed_stats_days([
    'views'         => ['2026-12-03' => 2000, '2026-12-02' => 500],
    'requests'      => ['2026-12-03' => 6],
    'profile_views' => ['2026-12-03' => 150],
    'watches'       => ['2026-12-03' => 400],
    'completions'   => ['2026-12-03' => 100],
    'likes'         => ['2026-11-01' => 99], // outside the window
], '2026-12-03', 3);
check('one row per day, newest first', array_column($days, 'date') === ['2026-12-03', '2026-12-02', '2026-12-01']);
check('every metric is present on every day', array_diff(FEED_STATS_METRICS, array_keys($days[2])) === [] && $days[2]['views'] === 0);
check('rates are derived', $days[0]['requests_per_1000'] === 3.0 && $days[0]['profile_views_per_1000'] === 75.0 && $days[0]['completion_pct'] === 25.0);
check('a day with views but no requests is 0.0, not empty', $days[1]['requests_per_1000'] === 0.0);
check('a day without views has no rate', $days[2]['requests_per_1000'] === null && $days[2]['completion_pct'] === null);
check('dates outside the window are ignored', array_sum(array_column($days, 'likes')) === 0);
check('month boundaries are handled', array_column(feed_stats_days([], '2027-01-01', 2), 'date') === ['2027-01-01', '2026-12-31']);
check('negative counts are treated as zero', feed_stats_days(['views' => ['2026-12-03' => -4]], '2026-12-03', 1)[0]['views'] === 0);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
