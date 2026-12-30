<?php
declare(strict_types=1);

// Run: php tests/php/feed_assembly_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/feed-assembly.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}
$c = static fn(int $id, int $author, string $cluster, float $score, ?string $city = null): array
    => ['id' => $id, 'author' => $author, 'cluster' => $cluster, 'city' => $city, 'score' => $score];
$none = ['clusters' => [], 'city' => null];
/** Longest run of equal values of $key in the assembled order. */
$maxRun = static function (array $ids, array $cands, string $key): int {
    $by = array_column($cands, null, 'id');
    $best = $run = 0;
    $prev = null;
    foreach ($ids as $id) {
        $run = $by[$id][$key] === $prev ? $run + 1 : 1;
        $prev = $by[$id][$key];
        $best = max($best, $run);
    }
    return $best;
};

// --- basics ---
check('no candidates, empty feed', feed_assemble([], $none) === []);
$mixed = [$c(1, 10, 'A', 90), $c(2, 20, 'B', 80), $c(3, 30, 'C', 70), $c(4, 40, 'D', 60)];
check('with nothing known the quality order is kept', feed_assemble($mixed, $none) === [1, 2, 3, 4]);
check('every candidate appears exactly once', (static function () use ($c, $none): bool {
    $cands = [];
    for ($i = 1; $i <= 57; $i++) {
        $cands[] = $c($i, $i % 4, ['A', 'B'][$i % 2], 100 - $i);
    }
    $out = feed_assemble($cands, $none);
    sort($out);
    return $out === range(1, 57);
})());
check('deterministic', feed_assemble($mixed, $none) === feed_assemble($mixed, $none));
check('unscored posts take part, behind scored ones', feed_assemble([$c(1, 10, 'A', 0), $c(2, 20, 'B', 5)], $none) === [2, 1]);

// --- personal ---
check('an interest lifts a close runner-up', feed_assemble([$c(1, 10, 'A', 100), $c(2, 20, 'B', 80)], ['clusters' => ['B' => 1.0], 'city' => null])[0] === 2);
check('but not a far weaker post', feed_assemble([$c(1, 10, 'A', 100), $c(2, 20, 'B', 20)], ['clusters' => ['B' => 1.0], 'city' => null])[0] === 1);
check('same city lifts a close runner-up, whatever the letter case', feed_assemble(
    [$c(1, 10, 'A', 100, 'İzmir'), $c(2, 20, 'B', 85, 'ANKARA')], ['clusters' => [], 'city' => 'Ankara'])[0] === 2);
check('a followed pro gets a small lift', feed_assemble([$c(1, 10, 'A', 100), $c(2, 20, 'B', 90)], $none, [20 => true])[0] === 2);
check('an already-seen post sinks', feed_assemble([$c(1, 10, 'A', 100), $c(2, 20, 'B', 50)], $none, [], [1 => true]) === [2, 1]);
check('no home city means no city boost for anyone', feed_assemble([$c(1, 10, 'A', 100, ''), $c(2, 20, 'B', 90, '')], $none) === [1, 2]);

// --- variety ---
$oneAuthor = [];
for ($i = 1; $i <= 6; $i++) {
    $oneAuthor[] = $c($i, 7, 'A', 100 - $i);
}
$withOthers = array_merge($oneAuthor, [$c(7, 8, 'B', 10), $c(8, 9, 'C', 9), $c(9, 11, 'B', 8)]);
$out = feed_assemble($withOthers, $none);
check('one pro never fills more than two slots in a row while others exist', array_slice($out, 0, 3) === [1, 2, 7]);
check('when only that pro is left the rest still appears', count($out) === 9 && $maxRun(array_slice($out, 0, 8), $withOthers, 'author') <= 3);
$oneCluster = [];
for ($i = 1; $i <= 8; $i++) {
    $oneCluster[] = $c($i, 100 + $i, 'A', 100 - $i);
}
$oneCluster[] = $c(9, 200, 'B', 5);
$oneCluster[] = $c(10, 201, 'C', 4);
$out = feed_assemble($oneCluster, $none);
check('at most three in a row from one cluster while others exist', array_slice($out, 0, 4) === [1, 2, 3, 9]);
check('a feed of a single cluster is still served in order', feed_assemble(array_slice($oneCluster, 0, 8), $none) === range(1, 8));

// --- discovery ---
$cands = [];
for ($i = 1; $i <= 30; $i++) {
    $cands[] = $c($i, $i, ['HOME', 'AUTO', 'MEDIA'][$i % 3], 200 - $i);
}
$cands[] = $c(99, 500, 'NEW_AREA', 1.0); // weak score, unfamiliar cluster
$profile = ['clusters' => ['HOME' => 1.0, 'AUTO' => 0.8, 'MEDIA' => 0.6], 'city' => null];
$out = feed_assemble($cands, $profile);
check('the 10th slot goes to an unfamiliar cluster', $out[9] === 99);
check('the slots before it follow the personal order', !in_array(99, array_slice($out, 0, 9), true));
$out2 = feed_assemble($cands, $profile, [], [99 => true]);
check('an unfamiliar post already seen is not used for discovery', $out2[9] !== 99);
check('with nothing unfamiliar the slot is a normal one', count(feed_assemble(array_slice($cands, 0, 30), $profile)) === 30);
$two = [$c(1, 1, 'HOME', 50), $c(2, 2, 'X', 90), $c(3, 3, 'Y', 80)];
$filler = [];
for ($i = 10; $i < 19; $i++) {
    $filler[] = $c($i, $i, ['HOME', 'AUTO'][$i % 2], 300 - $i);
}
$out3 = feed_assemble(array_merge($filler, $two), ['clusters' => ['HOME' => 1.0, 'AUTO' => 1.0], 'city' => null]);
check('discovery takes the best-quality unfamiliar post', $out3[9] === 2);

// --- snapshot ---
$key = feed_snapshot_key(5, '', '');
check('snapshot key depends on viewer and filters', $key !== feed_snapshot_key(6, '', '') && $key !== feed_snapshot_key(5, 'HOME_TECH', '') && $key !== feed_snapshot_key(5, '', 'boya'));
$snap = ['key' => $key, 'ids' => [3, '4', 5], 'at' => 1000];
check('a fresh snapshot is used', feed_snapshot_ids($snap, $key, 1000 + 60) === [3, 4, 5]);
check('an old snapshot is not', feed_snapshot_ids($snap, $key, 1000 + FEED_SNAPSHOT_SECONDS + 1) === null);
check('a snapshot for other filters is not', feed_snapshot_ids($snap, feed_snapshot_key(5, 'HOME_TECH', ''), 1060) === null);
check('garbage in the session is ignored', feed_snapshot_ids('x', $key, 1) === null && feed_snapshot_ids(['key' => $key], $key, 1) === null
    && feed_snapshot_ids(['key' => $key, 'ids' => [1], 'at' => 5000], $key, 1000) === null);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
