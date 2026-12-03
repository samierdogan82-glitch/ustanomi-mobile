<?php
declare(strict_types=1);

// Run: php tests/php/story_highlights_test.php   (exit code 1 on failure)
// Highlight queries run on pdo_sqlite when available.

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
function throws(callable $f): bool
{
    try {
        $f();
        return false;
    } catch (InvalidArgumentException) {
        return true;
    }
}

// Titles and id lists
check('title trimmed, one line', normalize_highlight_title("  Banyo\n işleri ") === 'Banyo işleri');
check('long Turkish title (30) ok', mb_strlen(normalize_highlight_title(str_repeat('ğ', 30))) === 30);
check('title over 30 rejected', throws(fn() => normalize_highlight_title(str_repeat('a', 31))));
check('empty title rejected', throws(fn() => normalize_highlight_title('   ')));
check('ids: distinct positive ints', highlight_story_ids(['3', 3, 5]) === [3, 5]);
check('ids: junk rejected', throws(fn() => highlight_story_ids(['x'])) && throws(fn() => highlight_story_ids('1,2')) && throws(fn() => highlight_story_ids([0])));
check('ids: over the limit rejected', throws(fn() => highlight_story_ids(range(1, USTANOMI_HIGHLIGHT_ITEMS_MAX + 1))));

// highlight_view: what a viewer is shown
$pub = ['id' => 1, 'media_url' => 'u1', 'media_type' => 'IMAGE', 'audience' => 'PUBLIC'];
$cf  = ['id' => 2, 'media_url' => 'u2', 'media_type' => 'VIDEO', 'audience' => 'CLOSE_FRIENDS'];
check('chosen cover used when visible', highlight_view([$pub, $cf], 2, false)['coverStoryId'] === 2);
$hidden = highlight_view([$pub], 2, false);
check('hidden chosen cover: falls back to a visible story', $hidden['coverStoryId'] === 1 && $hidden['coverUrl'] === 'u1');
check('count is the visible count only', $hidden['count'] === 1);
check('no visible item: visitor sees nothing', highlight_view([], 2, false) === null);
check('owner still sees an empty highlight', highlight_view([], null, true)['count'] === 0);
check('close-friends cover flagged for the cookie', highlight_view([$cf], 2, false)['coverCloseFriends'] === true);

if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('CREATE TABLE users (id INT, full_name TEXT, is_verified_master INT, is_suspended INT, handle TEXT)');
    $pdo->exec('CREATE TABLE pro_social_profiles (user_id INT, handle TEXT)');
    $pdo->exec('CREATE TABLE pro_stories (id INTEGER PRIMARY KEY, author_user_id INT, media_type TEXT, media_filename TEXT,
        duration_ms INT, caption TEXT, sticker_json TEXT, audience TEXT, moderation_state TEXT, created_at TEXT, expires_at TEXT)');
    $pdo->exec('CREATE TABLE story_audience (story_id INT, user_id INT)');
    $pdo->exec('CREATE TABLE close_friends (owner_user_id INT, friend_user_id INT)');
    $pdo->exec('CREATE TABLE story_highlights (id INTEGER PRIMARY KEY, owner_user_id INT, title TEXT, cover_story_id INT)');
    $pdo->exec('CREATE TABLE story_highlight_items (highlight_id INT, story_id INT)');
    [$A, $B, $C] = [1, 2, 3];
    $pdo->exec("INSERT INTO users VALUES ($A, 'A', 1, 0, NULL), ($B, 'B', 0, 0, NULL), ($C, 'C', 0, 0, NULL)");
    $file = static fn(int $n): string => str_pad((string)$n, 32, 'a') . '.jpg';
    $story = static function (int $id, string $aud, string $expires, string $state = 'VISIBLE') use ($pdo, $A, $file): void {
        $pdo->prepare("INSERT INTO pro_stories VALUES (:id, :a, 'IMAGE', :f, 5000, '', NULL, :aud, :st, '2026-12-01 10:00:00', :ex)")
            ->execute([':id' => $id, ':a' => $A, ':f' => $file($id), ':aud' => $aud, ':st' => $state, ':ex' => $expires]);
        if ($aud === 'CLOSE_FRIENDS') {
            $pdo->exec("INSERT INTO story_audience SELECT $id, friend_user_id FROM close_friends WHERE owner_user_id = $A");
        }
    };
    $pdo->exec("INSERT INTO close_friends VALUES ($A, $B)");
    $expired = '2026-11-01 00:00:00';   // long gone: only highlights keep it
    $story(10, 'PUBLIC', $expired);
    $story(11, 'CLOSE_FRIENDS', $expired);
    $story(12, 'PUBLIC', '2099-01-01 00:00:00');
    // Highlight 1: mixed (public 10 + private 11, private cover). Highlight 2: only private 11.
    $pdo->exec("INSERT INTO story_highlights VALUES (1, $A, 'Karışık', 11), (2, $A, 'Özel', 11), (3, $A, 'Diğer', 12)");
    $pdo->exec('INSERT INTO story_highlight_items VALUES (1, 10), (1, 11), (2, 11), (3, 12), (3, 10)');
    $ids = static fn(array $items): array => array_map(static fn(array $r): int => (int)$r['id'], $items);
    $v = static fn(int $viewer) => highlight_visible_items($pdo, [1, 2, 3], $viewer);

    check('expired story stays playable from a highlight', $ids($v($C)[1] ?? []) === [10]);
    check('owner sees everything', $ids($v($A)[1]) === [10, 11] && $ids($v($A)[2]) === [11]);
    check('close friend B sees the private item', $ids($v($B)[1]) === [10, 11]);
    check('outsider C: private item hidden', $ids($v($C)[1]) === [10] && !isset($v($C)[2]));
    $hv = highlight_view($v($C)[1], 11, false);
    check('mixed: C gets a visible cover, not the private one', $hv['coverStoryId'] === 10 && $hv['count'] === 1);
    check('only-private highlight: C is shown nothing', highlight_view($v($C)[2] ?? [], 11, false) === null);
    check('private media URL never names the file', !str_contains((string)$v($B)[1][1]['media_url'], $file(11)) && !isset($v($B)[1][1]['media_filename']));

    $pdo->exec("INSERT INTO close_friends VALUES ($A, $C)");
    check('C added later: still no access to the older private story', !in_array(11, $ids($v($C)[1]), true));
    $pdo->exec("DELETE FROM close_friends WHERE friend_user_id = $B");
    check('B removed from the list: private item gone at once', $ids($v($B)[1]) === [10] && !isset($v($B)[2]));

    // Removing an item from one highlight leaves the story and its other highlights.
    $pdo->exec('DELETE FROM story_highlight_items WHERE highlight_id = 3 AND story_id = 10');
    check('remove from one highlight only', $ids($v($A)[1]) === [10, 11] && $ids($v($A)[3]) === [12]);
    // Deleting a highlight never deletes stories.
    $pdo->exec('DELETE FROM story_highlights WHERE id = 1');
    $pdo->exec('DELETE FROM story_highlight_items WHERE highlight_id = 1');
    check('deleting a highlight keeps the story', (int)$pdo->query('SELECT COUNT(*) FROM pro_stories WHERE id IN (10, 11)')->fetchColumn() === 2);
    // Deleting the source story closes it everywhere.
    $pdo->exec("UPDATE pro_stories SET moderation_state = 'DELETED' WHERE id = 11");
    check('deleted story no longer opens from a highlight', !isset($v($A)[2]));

    check('own_story_ids: only mine and not deleted', own_story_ids($pdo, [10, 11, 12, 999], $A) === [10, 12]);
    check('own_story_ids: someone else gets nothing', own_story_ids($pdo, [10, 12], $C) === []);
    check('own_highlight: owner yes, other no', own_highlight($pdo, 3, $A) !== null && own_highlight($pdo, 3, $C) === null);
} else {
    echo "SKIPPED: pdo_sqlite not loaded (highlight queries)\n";
}

// Endpoint wiring (read the sources)
$api = (string)file_get_contents(__DIR__ . '/../../api/stories.php');
// The whole highlight_* block: from its guard to its closing "unknown action".
$hs  = (int)strpos($api, "str_starts_with(\$action, 'highlight_')");
$w   = substr($api, $hs, (int)strpos($api, "'Bilinmeyen işlem.'], 400);", $hs) - $hs);
check('writes are owner-only with a uniform 404', str_contains($w, 'own_highlight($pdo, (int)($payload[\'id\'] ?? 0), $uid)') && str_contains($w, "'Öne çıkan bulunamadı.'], 404"));
check('create/add accept only my own stories', substr_count($w, 'own_story_ids($pdo,') === 2);
check('writes are rate limited', str_contains($w, "enforce_waf_rate_limit('story_highlight'"));
check('cover must be an item of the highlight', str_contains($w, 'Kapak bu öne çıkandaki bir hikâye olmalı.'));
check('delete removes the collection only', str_contains($w, 'DELETE FROM story_highlights WHERE id = :h AND owner_user_id = :u') && !str_contains($w, 'pro_stories SET moderation_state'));
$r = substr($api, (int)strpos($api, "\$action === 'highlights'"), 2600);
check('a block hides all highlights', str_contains($r, 'is_blocked_between($pdo, $viewer, $owner)'));
check('list goes through highlight_view', str_contains($r, 'highlight_view('));
check('one highlight: 404 when nothing is visible', str_contains($api, "\$items === [] ||"));
check('archive is the owner\'s own only', str_contains($api, 'FROM pro_stories WHERE author_user_id = :u AND moderation_state = "VISIBLE"'));
$media = (string)file_get_contents(__DIR__ . '/../../api/story_media.php');
check('expired private media: owner or highlight only, access rule still applies', str_contains($media, 'OR s.author_user_id = :own OR EXISTS') && str_contains($media, 'story_highlight_items hi') && str_contains($media, 'story_access_sql('));

check('a retried create returns the first highlight (clientRequestId)', str_contains($w, "story_client_request_id(\$payload['clientRequestId'] ?? null)") && str_contains($w, "getCode() === '23000'"));
check('duplicate item links are ignored', substr_count($w, 'INSERT IGNORE INTO story_highlight_items') === 2);
$mig = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_12_story_highlights.sql');
check('migration: one highlight per (owner, request key)', str_contains($mig, 'UNIQUE KEY uq_highlight_request (owner_user_id, client_request_id)'));
check('titles go out as plain JSON text, not HTML-escaped', !str_contains($api, "e((string)\$r['title'])") && !str_contains($api, "e((string)\$hl['title'])"));

exit($failures === 0 ? 0 : 1);
