<?php
declare(strict_types=1);

// Run: php tests/php/story_stickers_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/stories.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

function sticker_error(string $json): ?string
{
    try {
        normalize_story_sticker($json);
        return null;
    } catch (InvalidArgumentException $e) {
        return $e->getMessage();
    }
}

$j = static fn(array $a): string => (string)json_encode($a, JSON_UNESCAPED_UNICODE);

// normalize_story_sticker
check('no sticker: null', normalize_story_sticker(null) === null && normalize_story_sticker('  ') === null);
check('text sticker', normalize_story_sticker($j(['type' => 'TEXT', 'text' => ' Bugün  indirim! ', 'y' => 0.3, 'color' => '#ffb020']))
    === ['type' => 'TEXT', 'text' => 'Bugün indirim!', 'y' => 0.3, 'color' => '#FFB020']);
check('unknown colour falls back to white', normalize_story_sticker($j(['type' => 'TEXT', 'text' => 'x', 'color' => 'red']))['color'] === '#FFFFFF');
check('y is clamped to 0.1..0.9', normalize_story_sticker($j(['type' => 'TEXT', 'text' => 'x', 'y' => 5]))['y'] === 0.9
    && normalize_story_sticker($j(['type' => 'TEXT', 'text' => 'x', 'y' => -1]))['y'] === 0.1);
check('missing y defaults to 0.7', normalize_story_sticker($j(['type' => 'QUESTION', 'text' => 'Ne sorarsın?']))['y'] === 0.7);
check('poll keeps two options', normalize_story_sticker($j(['type' => 'POLL', 'text' => 'Hangisi?', 'options' => ['Mat', 'Parlak']]))['options'] === ['Mat', 'Parlak']);
check('poll with one option rejected', sticker_error($j(['type' => 'POLL', 'text' => 'x', 'options' => ['a']])) === 'Ankette iki seçenek olmalı.');
check('poll with three options rejected', sticker_error($j(['type' => 'POLL', 'text' => 'x', 'options' => ['a', 'b', 'c']])) !== null);
check('empty option rejected', sticker_error($j(['type' => 'POLL', 'text' => 'x', 'options' => ['a', ' ']])) !== null);
check('long option rejected', sticker_error($j(['type' => 'POLL', 'text' => 'x', 'options' => ['a', str_repeat('b', 26)]])) !== null);
check('empty text rejected', sticker_error($j(['type' => 'TEXT', 'text' => '   '])) === 'Çıkartma metni boş olamaz.');
check('over 80 chars rejected', sticker_error($j(['type' => 'TEXT', 'text' => str_repeat('a', 81)])) !== null);
check('control characters become spaces', normalize_story_sticker($j(['type' => 'TEXT', 'text' => "a\u{0000}\nb"]))['text'] === 'a b');
check('unknown type rejected', sticker_error($j(['type' => 'LINK', 'text' => 'x'])) === 'Geçersiz çıkartma türü.');
check('broken JSON rejected', sticker_error('{nope') === 'Geçersiz çıkartma.');
check('extra keys never stored', !array_key_exists('url', normalize_story_sticker($j(['type' => 'QUESTION', 'text' => 'x', 'url' => 'https://evil']))));
check('stored broken sticker reads as none', story_sticker_out('{nope') === null && story_sticker_out(null) === null);

// story_poll_results
$r = story_poll_results([
    ['story_id' => 1, 'option_index' => 0, 'user_id' => 5],
    ['story_id' => 1, 'option_index' => 1, 'user_id' => 6],
    ['story_id' => 1, 'option_index' => 1, 'user_id' => 7],
    ['story_id' => 2, 'option_index' => 3, 'user_id' => 7],
], 6);
check('counts per option', $r[1]['counts'] === [1, 2]);
check('my vote', $r[1]['myVote'] === 1);
check('bad option index ignored', $r[2]['counts'] === [0, 0] && $r[2]['myVote'] === null);

// story_groups carries the sticker
$groups = story_groups([[
    'id' => 9, 'author_user_id' => 3, 'handle' => 'ali', 'full_name' => 'Ali', 'is_verified_master' => 1,
    'media_type' => 'IMAGE', 'media_url' => 'u', 'duration_ms' => 5000, 'caption' => '',
    'sticker_json' => $j(['type' => 'QUESTION', 'text' => 'Sor bakalım', 'y' => 0.5]),
    'created_at' => '2026-12-01 10:00:00', 'expires_at' => '2026-12-02 10:00:00', 'seen' => 0,
]], 1);
check('feed story has its sticker', ($groups[0]['stories'][0]['sticker']['type'] ?? null) === 'QUESTION');

// Endpoint wiring (read the source)
$src = (string)file_get_contents(__DIR__ . '/../../api/stories.php');
$seg = static fn(string $from): string => substr($src, (int)strpos($src, $from), 1500);
$vote = $seg("\$action === 'vote'");
check('vote: rate limited, POLL story only, blocks respected', str_contains($vote, "enforce_waf_rate_limit('story_vote'") && str_contains($vote, "story_with_sticker(\$pdo, \$storyId, 'POLL', \$uid)") && str_contains($vote, 'is_blocked_between'));
check('vote: once per person', str_contains($vote, 'INSERT IGNORE INTO story_poll_votes'));
check('vote: owner cannot vote, option 0/1 only', str_contains($vote, "'max_range' => 1") && str_contains($vote, "(int)\$story['author_user_id'] === \$uid"));
$ans = $seg("\$action === 'answer'");
check('answer: QUESTION story only, rate limited', str_contains($ans, "story_with_sticker(\$pdo, \$storyId, 'QUESTION', \$uid)") && str_contains($ans, "enforce_waf_rate_limit('story_answer'"));
$list = $seg("\$action === 'answers'");
check('answers: owner only, uniform 404', str_contains($list, 'author_user_id = :u') && str_contains($list, "'Hikâye bulunamadı.'], 404"));
check('answers hide blocked users', str_contains($list, 'blocked_filter_sql'));
check('create validates the sticker', str_contains($src, "normalize_story_sticker(isset(\$payload['sticker'])"));
check('expired stories take no votes / answers', str_contains($src, 'expires_at > UTC_TIMESTAMP()'));

exit($failures === 0 ? 0 : 1);
