<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: every endpoint that reads talent_posts.author_user_id,
 * pro_stories.author_user_id or pro_follows.target_user_id answers without a
 * server error (migration 2027_01_03_author_columns). The other tests cover
 * what these endpoints return; this one walks the queries they do not reach.
 * Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/author_columns_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/auth-sessions.php';
load_env_file();
$host = getenv('DB_HOST') ?: '';
if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
    echo "SKIPPED: no local DB_HOST configured (this is expected in CI).\n";
    exit(0);
}
$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}
$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();

function call(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_HTTPHEADER => array_merge(['Content-Type: application/json'], $headers), CURLOPT_TIMEOUT => 15]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}
function sign_in(PDO $pdo, string $base, int $userId, string $name): array
{
    $jar = sys_get_temp_dir() . "/acol-test-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}

// Reports keep their reporter (ON DELETE RESTRICT): they go first.
$wipe = static function (string $where) use ($pdo): void {
    $pdo->exec("DELETE FROM moderation_reports WHERE reporter_user_id IN (SELECT id FROM (SELECT id FROM users WHERE $where) x)");
    $pdo->exec("DELETE FROM users WHERE $where");
};
$wipe("email LIKE 'acol-test-%@test.local' OR handle LIKE 'acoltest%'");
$pdo->exec('DELETE FROM rate_limits');
$mk = static function (string $tag, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role, handle, is_verified_master) VALUES (:e, '', 'x', :n, :r, :h, :v)")
        ->execute([':e' => "acol-test-$tag@test.local", ':n' => "Kolon $tag", ':r' => $role, ':h' => "acoltest$tag", ':v' => $role === 'MASTER' ? 1 : 0]);
    return (int)$pdo->lastInsertId();
};
$pro  = $mk('pro', 'MASTER');
$cust = $mk('cust', 'CUSTOMER');
$pdo->prepare("INSERT INTO pro_social_profiles (user_id, handle, profession_title, city, district) VALUES (:u, 'acoltestpro', 'Elektrikçi', 'Ankara', 'Çankaya')")->execute([':u' => $pro]);
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description, video_filename)
    VALUES (:u, 'acoltestpro', 'HOME_TECH', 'Acoltest pano montajı', 'd', 'acol-test.mp4')")->execute([':u' => $pro]);
$post = (int)$pdo->lastInsertId();
$pdo->prepare('UPDATE talent_posts SET likes_count = 11000, total_gift_coins = 1250 WHERE id = ?')->execute([$post]);
$pdo->prepare("INSERT INTO pro_stories (author_user_id, media_type, media_filename, media_mime, media_size_bytes, duration_ms, caption, audience, sticker_json, created_at, expires_at)
    VALUES (:u, 'IMAGE', 'acol-test.png', 'image/png', 68, 5000, 'c', 'PUBLIC', :s, UTC_TIMESTAMP(), UTC_TIMESTAMP() + INTERVAL 1 DAY)")
    ->execute([':u' => $pro, ':s' => json_encode(['type' => 'POLL', 'text' => 'Hangisi?', 'options' => ['A', 'B'], 'y' => 0.5], JSON_UNESCAPED_UNICODE)]);
$story = (int)$pdo->lastInsertId();

[$jarC, $hC] = sign_in($pdo, $base, $cust, 'c');
[$jarP, $hP] = sign_in($pdo, $base, $pro, 'p');
$social  = "$base/api/social.php";
$stories = "$base/api/stories.php";
$feed    = "$base/api/talent_feed.php";

/** One request per query that names a renamed column; value = accepted status codes. */
$ok = static function (string $name, array $r, array $codes = [200, 201]): void {
    check("$name ({$r['code']})", in_array($r['code'], $codes, true) && ($r['body']['status'] ?? '') !== '' );
};

// --- follows ---
$ok('follow', call($jarC, 'POST', $social, ['action' => 'follow', 'targetId' => $pro, 'on' => true], $hC));
$ok('followers list', call($jarP, 'GET', "$social?action=followers"));
$ok('following list', call($jarC, 'GET', "$social?action=following"));
$r = call($jarC, 'GET', "$social?action=state&ids=$post");
$ok('state', $r);
check('state knows the follow', in_array($pro, array_map('intval', $r['body']['following'] ?? []), true));
$ok('own profile numbers', call($jarP, 'GET', "$base/api/me.php"));

// --- posts ---
$ok('feed for you', call($jarC, 'GET', "$feed?scope=foryou"));
$r = call($jarC, 'GET', "$feed?scope=following");
$ok('feed following', $r);
check('following feed holds the followed post', in_array($post, array_map(static fn(array $v): int => (int)($v['id'] ?? 0), $r['body']['talents'] ?? []), true));
$ok('explore search', call($jarC, 'GET', "$base/api/search_marketplace.php?q=Acoltest"));
$profile = call($jarC, 'GET', "$social?action=profile&handle=acoltestpro");
$ok('public profile', $profile);
check('profile contains the fixture post', (int)($profile['body']['posts'][0]['id'] ?? 0) === $post);
foreach (['feed' => $r['body']['talents'], 'profile' => $profile['body']] as $label => $payload) {
    $json = json_encode($payload, JSON_THROW_ON_ERROR);
    check("$label omits giftLevel and coin totals", !preg_match('/"(giftLevel|giftCoinsTotal|totalGiftCoins)"\s*:/', $json));
}
$ok('like', call($jarC, 'POST', $social, ['action' => 'like', 'targetId' => $post, 'on' => true], $hC));
$ok('save', call($jarC, 'POST', $social, ['action' => 'save', 'targetId' => $post, 'on' => true], $hC));
$ok('liked list', call($jarC, 'GET', "$social?action=liked"));
$ok('saved list', call($jarC, 'GET', "$social?action=saved"));
$r = call($jarC, 'POST', $social, ['action' => 'comment', 'talentPostId' => $post, 'body' => 'Eline sağlık'], $hC);
$ok('comment', $r);
$comment = (int)($r['body']['comment']['id'] ?? 0);
$ok('comments list', call($jarP, 'GET', "$social?action=comments&talentPostId=$post"));
$ok('pin comment (post owner)', call($jarP, 'POST', $social, ['action' => 'pin_comment', 'commentId' => $comment, 'on' => true], $hP));
$ok('delete comment (post owner)', call($jarP, 'POST', $social, ['action' => 'delete_comment', 'commentId' => $comment], $hP));
$ok('record view', call($jarC, 'POST', $feed, ['action' => 'record_view', 'talentPostId' => $post], $hC));
$ok('record watch', call($jarC, 'POST', $feed, ['action' => 'record_watch', 'talentPostId' => $post, 'watchedMs' => 4000], $hC));
$ok('not interested', call($jarC, 'POST', $feed, ['action' => 'not_interested', 'talentPostId' => $post, 'on' => true], $hC));
$ok('report a post', call($jarC, 'POST', "$base/api/report_content.php", ['targetType' => 'TALENT_POST', 'targetId' => $post, 'reasonCode' => 'SPAM'], $hC));
$ok('gift summary', call($jarC, 'GET', "$base/api/post_gift.php?postId=$post"));
$ok('update post (owner)', call($jarP, 'POST', $social, ['action' => 'update_post', 'postId' => $post, 'skillTitle' => 'Acoltest pano montajı', 'description' => 'yeni'], $hP));

$r = call($jarP, 'POST', $feed, ['action' => 'share_talent', 'skillTitle' => 'Acoltest priz değişimi', 'description' => 'Aynı gün', 'clusterCode' => 'HOME_TECH'], $hP);
$ok('text post create', $r);
check('the new post belongs to its author', (int)$pdo->query("SELECT COUNT(*) FROM talent_posts WHERE author_user_id = $pro")->fetchColumn() === 2);

// --- stories ---
$ok('story strip', call($jarC, 'GET', "$stories?action=feed"));
$ok('stories of one account', call($jarC, 'GET', "$stories?action=pro&proUserId=$pro"));
$ok('mark viewed', call($jarC, 'POST', $stories, ['action' => 'view', 'storyId' => $story], $hC));
$ok('poll vote', call($jarC, 'POST', $stories, ['action' => 'vote', 'storyId' => $story, 'option' => 0], $hC));
$ok('viewers (owner)', call($jarP, 'GET', "$stories?action=viewers&storyId=$story"));
$ok('answers (owner)', call($jarP, 'GET', "$stories?action=answers&storyId=$story"));
$ok('archive (owner)', call($jarP, 'GET', "$stories?action=archive"));
$ok('highlights of an account', call($jarC, 'GET', "$stories?action=highlights&userId=$pro"));
$r = call($jarP, 'POST', $stories, ['action' => 'highlight_create', 'title' => 'İşler', 'storyIds' => [$story]], $hP);
$ok('highlight create (owner)', $r);
$hid = (int)($r['body']['id'] ?? 0);
$ok('highlight stories', call($jarC, 'GET', "$stories?action=highlight&id=$hid"));
$ok('highlight items (owner)', call($jarP, 'POST', $stories, ['action' => 'highlight_items', 'id' => $hid, 'add' => [$story], 'remove' => []], $hP));
$ok('report a story', call($jarC, 'POST', "$base/api/report_content.php", ['targetType' => 'STORY', 'targetId' => $story, 'reasonCode' => 'SPAM'], $hC));
// Media of a story whose file does not exist: found in the table, then 404 on the file.
$m = call($jarC, 'GET', "$base/api/story_media.php?id=$story");
check("story media reaches the row ({$m['code']})", in_array($m['code'], [200, 404], true));
$ok('delete story (owner)', call($jarP, 'POST', $stories, ['action' => 'delete', 'storyId' => $story], $hP));

// --- messages and admin lists that count posts / follows ---
$ok('message inbox', call($jarC, 'GET', "$base/api/dm_chat_escrow.php?action=inbox"));

// --- post delete, then account deletion (touches all three tables) ---
$ok('delete post (owner)', call($jarP, 'POST', $social, ['action' => 'delete_post', 'postId' => $post], $hP));
$ok('delete account', call($jarC, 'POST', "$base/api/delete_account.php", ['confirm' => true], $hC));
check('the follow went with the account', (int)$pdo->query("SELECT COUNT(*) FROM pro_follows WHERE follower_user_id = $cust")->fetchColumn() === 0);
check('the deleted account gave its handle back', $pdo->query("SELECT handle FROM users WHERE id = $cust")->fetchColumn() === null);

// The deleted account's e-mail was anonymised: remove both rows by id.
$wipe("id IN ($pro, $cust)");
echo PHP_EOL . ($failures === 0 ? 'ALL PASSED' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
