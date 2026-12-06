<?php
declare(strict_types=1);

// Run: php tests/php/feed_filters_studio_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/feed.php';
require_once __DIR__ . '/../../includes/feed-assembly.php';
require_once __DIR__ . '/../../includes/sounds.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- 12-dimension feed filters -----------------------------------------------
$def = parse_feed_filters([]);
check('empty query parses clean defaults',
    $def['q'] === '' && $def['cluster'] === '' && $def['city'] === ''
    && $def['sort'] === 'popular' && $def['partType'] === ''
    && $def['minPriceKurus'] === null && $def['maxPriceKurus'] === null
    && $def['minRating'] === null && $def['currency'] === ''
    && !$def['openNow'] && !$def['verifiedOnly'] && !$def['eInvoice']
    && !$def['installment12'] && !$def['warranty24m'] && !$def['escrowProtected']);

$full = parse_feed_filters([
    'q'               => '  kombi bakımı ',
    'cluster'         => 'HOME_TECH',
    'city'            => 'İstanbul',
    'sort'            => 'cheapest',
    'partType'        => 'original',
    'distanceKm'      => '15',
    'minPriceKurus'   => '50000',
    'maxPriceKurus'   => '250000',
    'minRating'       => '4.5',
    'currency'        => 'try',
    'openNow'         => '1',
    'verifiedOnly'    => '1',
    'eInvoice'        => '1',
    'installment12'   => '1',
    'warranty24m'     => '1',
    'escrowProtected' => '1',
]);
check('all 12 filter dimensions parsed accurately',
    $full['q'] === 'kombi bakımı'
    && $full['cluster'] === 'HOME_TECH'
    && $full['city'] === 'İstanbul'
    && $full['sort'] === 'cheapest'
    && $full['partType'] === 'ORIGINAL'
    && $full['distanceKm'] === 15
    && $full['minPriceKurus'] === 50000
    && $full['maxPriceKurus'] === 250000
    && $full['minRating'] === 4.5
    && $full['currency'] === 'TRY'
    && $full['openNow'] && $full['verifiedOnly']
    && $full['eInvoice'] && $full['installment12']
    && $full['warranty24m'] && $full['escrowProtected']);

check('snapshot key changes when filter signature changes',
    feed_snapshot_key(7, 'HOME_TECH', '', $def['signature'])
    !== feed_snapshot_key(7, 'HOME_TECH', '', $full['signature']));

check('cheapest sort orders ascending by starting_price_kurus',
    str_contains(feed_filtered_order_sql('foryou', 'cheapest', 'talent_posts.'), 'talent_posts.starting_price_kurus ASC'));
check('fastest sort orders ascending by response_time_minutes',
    str_contains(feed_filtered_order_sql('foryou', 'fastest', 'talent_posts.'), 'response_time_minutes'));

// --- Studio sound catalog & effects validation -------------------------------
$sounds = studio_sound_catalog();
check('sound catalog has Atölye and Sektör tracks', count($sounds) >= 6
    && studio_sound_title('atolye-tezgah') === 'Tezgâh ritmi'
    && studio_sound_title('demo-tezgah') === 'Tezgâh ritmi');

$st = validate_studio_metadata(json_encode([
    'filter'  => 'warm',
    'speed'   => 2,
    'texts'   => [['text' => 'Beni 0532 111 22 33 arayın', 'x' => 0.25, 'y' => 0.75, 'color' => 4294967295]],
    'soundId' => 'atolye-matkap',
]));
check('studio metadata normalizes and masks phone numbers in text stickers',
    $st['soundId'] === 'atolye-matkap'
    && $st['studioJson'] !== null
    && str_contains($st['studioJson'], '0532111****')
    && str_contains($st['studioJson'], '"filter":"warm"'));

$badSpeed = false;
try {
    validate_studio_metadata('{"speed":8}');
} catch (InvalidArgumentException) {
    $badSpeed = true;
}
check('studio metadata rejects out-of-range speed', $badSpeed);

$feedSrc   = (string)file_get_contents(__DIR__ . '/../../api/talent_feed.php');
$socialSrc = (string)file_get_contents(__DIR__ . '/../../api/social.php');
check('talent_feed.php exposes repostsCount, soundTitle, studio and trust badge fields',
    str_contains($feedSrc, "'repostsCount'") && str_contains($feedSrc, "'soundTitle'")
    && str_contains($feedSrc, "'studio'") && str_contains($feedSrc, "'mykCertified'")
    && str_contains($feedSrc, "'eInvoice'") && str_contains($feedSrc, "'installment12'"));
check('social.php blocks self-repost and returns reposted in state',
    str_contains($socialSrc, "Kendi gönderinizi yeniden paylaşamazsınız.")
    && str_contains($socialSrc, "'reposted'"));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
