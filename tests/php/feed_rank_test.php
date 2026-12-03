<?php
declare(strict_types=1);

// Run: php tests/php/feed_rank_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/feed.php';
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
$hour = 3600;
$base = ['likes' => 20, 'comments' => 4, 'saves' => 3, 'requests' => 1, 'views' => 400, 'age_seconds' => 5 * $hour];
$s = static fn(array $over = []): float => feed_rank_score($over + $base);

// --- flag ---
putenv('USTANOMI_FEED_RANK');
check('off by default', feed_rank_enabled() === false);
putenv('USTANOMI_FEED_RANK=1');
check('on with =1', feed_rank_enabled() === true);
putenv('USTANOMI_FEED_RANK=true');
check('only "1" switches it on', feed_rank_enabled() === false);
putenv('USTANOMI_FEED_RANK');

// --- order sql ---
check('unranked foryou keeps the trending order', str_starts_with(feed_order_sql('foryou'), ' ORDER BY trending_score DESC'));
check('ranked foryou leads with rank_score, then trending', str_starts_with(feed_order_sql('foryou', 'p.', true), ' ORDER BY p.rank_score DESC, p.trending_score DESC'));
check('ranked order still ends with a unique tiebreak', str_ends_with(feed_order_sql('foryou', '', true), 'id DESC'));
check('following ignores ranking', feed_order_sql('following', '', true) === feed_order_sql('following'));

// --- engagement rate ---
$empty = feed_rank_engagement_rate([]);
check('no data gives the prior rate', abs($empty - FEED_RANK_PRIOR_RATE) < 1e-9);
check('a quote request outweighs a like', feed_rank_engagement_rate(['requests' => 1, 'views' => 100]) > feed_rank_engagement_rate(['likes' => 1, 'views' => 100]));
check('save > comment > like', feed_rank_engagement_rate(['saves' => 1, 'views' => 100]) > feed_rank_engagement_rate(['comments' => 1, 'views' => 100])
    && feed_rank_engagement_rate(['comments' => 1, 'views' => 100]) > feed_rank_engagement_rate(['likes' => 1, 'views' => 100]));
check('same actions over more views is a lower rate', feed_rank_engagement_rate(['likes' => 10, 'views' => 1000]) < feed_rank_engagement_rate(['likes' => 10, 'views' => 100]));
check('2 likes on 2 views does not beat 200 likes on 1000 views', feed_rank_engagement_rate(['likes' => 2, 'views' => 2]) < feed_rank_engagement_rate(['likes' => 200, 'views' => 1000]));
check('likes without counted views are not a 100% rate', feed_rank_engagement_rate(['likes' => 500, 'views' => 0]) <= FEED_RANK_RATE_CAP);
check('rate is capped', feed_rank_engagement_rate(['requests' => 10000, 'views' => 10000]) === FEED_RANK_RATE_CAP);
check('negative counters are treated as zero', feed_rank_engagement_rate(['likes' => -5, 'views' => -3]) === $empty);

// --- recency ---
check('new post has full recency', abs(feed_rank_recency(0) - 1.0) < 1e-9);
$half = feed_rank_recency(FEED_RANK_HALF_LIFE_HOURS);
check('after one half-life the decaying part is halved', abs($half - (FEED_RANK_EVERGREEN + (1 - FEED_RANK_EVERGREEN) / 2)) < 1e-9);
check('very old posts keep the evergreen floor', abs(feed_rank_recency(24 * 365) - FEED_RANK_EVERGREEN) < 1e-6);
check('recency never rises with age', feed_rank_recency(10) > feed_rank_recency(11));

// --- author ---
check('plain author is neutral', feed_rank_author(false, 0, 0) === 1.0);
check('verified helps', feed_rank_author(true, 0, 0) > 1.0);
check('two reviews move nothing yet', feed_rank_author(false, 5.0, 2) === 1.0);
check('a good rating helps, a poor one does not hurt below neutral', feed_rank_author(false, 5.0, 10) > feed_rank_author(false, 4.0, 10)
    && feed_rank_author(false, 2.0, 10) === 1.0);

// --- score ---
check('score is positive and finite', $s() > 0 && is_finite($s()));
check('older is lower, all else equal', $s(['age_seconds' => 200 * $hour]) < $s());
check('more requests is higher', $s(['requests' => 6]) > $s());
check('open reports push down', $s(['open_reports' => 2]) < $s() && $s(['open_reports' => 4]) < $s(['open_reports' => 2]));
check('verified, well-rated author is higher', $s(['verified' => true, 'rating_avg' => 4.9, 'rating_count' => 12]) > $s());
$fresh = ['likes' => 0, 'comments' => 0, 'saves' => 0, 'requests' => 0, 'views' => 5, 'age_seconds' => $hour];
check('a brand-new post gets the exploration boost', feed_rank_score($fresh) > feed_rank_score(['views' => 30] + $fresh));
check('the boost ends after the window', feed_rank_score(['age_seconds' => 49 * $hour] + $fresh) < feed_rank_score(['age_seconds' => 47 * $hour] + $fresh) / 1.3);
// The old order's failure: a months-old hit stayed above everything.
$oldHit = ['likes' => 900, 'comments' => 40, 'saves' => 30, 'requests' => 4, 'views' => 30000, 'age_seconds' => 120 * 24 * $hour];
$newGood = ['likes' => 40, 'comments' => 8, 'saves' => 9, 'requests' => 3, 'views' => 500, 'age_seconds' => 20 * $hour];
check('a fresh post that converts beats a months-old hit', feed_rank_score($newGood) > feed_rank_score($oldHit));
check('a dead old post ranks below a new one with no data', feed_rank_score(['views' => 5000, 'age_seconds' => 90 * 24 * $hour]) < feed_rank_score($fresh));
check('deterministic', $s() === $s());

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
