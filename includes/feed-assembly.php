<?php

declare(strict_types=1);

/**
 * Builds a signed-in viewer's "Senin için" order from the best candidates:
 * quality score x personal multiplier, then two fairness rules.
 *
 *  - Variety: never more than FEED_MAX_RUN_AUTHOR posts in a row from one
 *    pro, nor FEED_MAX_RUN_CLUSTER in a row from one profession cluster.
 *  - Discovery: every FEED_EXPLORE_EVERY-th slot goes to the best unseen
 *    post from a cluster the viewer has shown no interest in, so tastes
 *    can widen instead of narrowing.
 *
 * No post is ever dropped: when the rules cannot be met the best remaining
 * post is taken. Pure; tested in tests/php/feed_assembly_test.php.
 */

require_once __DIR__ . '/feed-affinity.php';

const FEED_CANDIDATES       = 300;
const FEED_MAX_RUN_AUTHOR   = 2;
const FEED_MAX_RUN_CLUSTER  = 3;
const FEED_EXPLORE_EVERY    = 10;
/** A cluster at or above this affinity is "known" to the viewer. */
const FEED_EXPLORE_MAX_AFFINITY = 0.2;
/** How long a scroll keeps the order it started with. */
const FEED_SNAPSHOT_SECONDS = 1800;

/**
 * @param list<array{id: int, author: int, cluster: string, city: ?string, score: float}> $candidates best quality first
 * @param array{clusters: array<string, float>, city: ?string} $profile
 * @param array<int, true> $followed author ids the viewer follows
 * @param array<int, true> $seen post ids the viewer already watched
 * @return list<int> post ids in feed order
 */
function feed_assemble(array $candidates, array $profile, array $followed = [], array $seen = []): array
{
    $homeCity = feed_city_key($profile['city'] ?? null);
    $pool = [];
    foreach ($candidates as $pos => $c) {
        $id = (int)$c['id'];
        $affinity = (float)($profile['clusters'][(string)$c['cluster']] ?? 0.0);
        $isSeen = isset($seen[$id]);
        $pool[$id] = [
            'id'      => $id,
            'author'  => (int)$c['author'],
            'cluster' => (string)$c['cluster'],
            // Unscored posts (0) still take part, behind everything scored.
            'personal' => max((float)$c['score'], 0.0001) * feed_personal_multiplier(
                $affinity,
                $homeCity !== '' && feed_city_key($c['city'] ?? null) === $homeCity,
                isset($followed[(int)$c['author']]),
                $isSeen
            ),
            'quality' => (float)$c['score'],
            'explore' => !$isSeen && $affinity < FEED_EXPLORE_MAX_AFFINITY,
            'pos'     => $pos,
        ];
    }
    // Personal order; the incoming (quality) order breaks ties, so the
    // result is the same on every run.
    uasort($pool, static fn(array $a, array $b): int => [$b['personal'], $a['pos']] <=> [$a['personal'], $b['pos']]);

    $fits = static function (array $c, array $out) use ($pool): bool {
        $n = count($out);
        $sameAuthor = 0;
        for ($i = $n - 1; $i >= 0 && $pool[$out[$i]]['author'] === $c['author']; $i--) {
            $sameAuthor++;
        }
        $sameCluster = 0;
        for ($i = $n - 1; $i >= 0 && $pool[$out[$i]]['cluster'] === $c['cluster']; $i--) {
            $sameCluster++;
        }
        return $sameAuthor < FEED_MAX_RUN_AUTHOR && $sameCluster < FEED_MAX_RUN_CLUSTER;
    };

    $remaining = $pool; // keeps personal order; entries are removed as placed
    $out = [];
    while ($remaining !== []) {
        $pick = null;
        if ((count($out) + 1) % FEED_EXPLORE_EVERY === 0) {
            // Discovery slot: best quality among the unfamiliar, if any fits.
            $bestQuality = -1.0;
            foreach ($remaining as $c) {
                if ($c['explore'] && $c['quality'] > $bestQuality && $fits($c, $out)) {
                    $bestQuality = $c['quality'];
                    $pick = $c['id'];
                }
            }
        }
        if ($pick === null) {
            foreach ($remaining as $c) {
                if ($fits($c, $out)) {
                    $pick = $c['id'];
                    break;
                }
            }
        }
        if ($pick === null) {
            $pick = array_key_first($remaining); // rules cannot be met: best remaining
        }
        $out[] = $pick;
        unset($remaining[$pick]);
    }
    return $out;
}

/** Identifies what a stored order was built for (filters change the feed). */
function feed_snapshot_key(int $viewer, string $cluster, string $tag, string $filterSig = ''): string
{
    $raw = $viewer . '|' . $cluster . '|' . $tag . ($filterSig !== '' ? '|' . $filterSig : '');
    return hash('sha256', $raw);
}

/**
 * The order a scroll started with, if it is still usable for this request.
 *
 * @param mixed $stored what was kept in the session
 * @return list<int>|null
 */
function feed_snapshot_ids(mixed $stored, string $key, int $now): ?array
{
    if (!is_array($stored) || ($stored['key'] ?? '') !== $key || !is_array($stored['ids'] ?? null)) {
        return null;
    }
    $age = $now - (int)($stored['at'] ?? 0);
    if ($age < 0 || $age > FEED_SNAPSHOT_SECONDS) {
        return null;
    }
    return array_values(array_map('intval', $stored['ids']));
}
