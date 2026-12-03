<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: the HLS queue and what the feed returns
 * (includes/video-hls.php; server started with USTANOMI_HLS=1). ffmpeg is
 * replaced by a stand-in that writes the files a real run would, so the
 * flow is tested without it. Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/video_hls_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/video-hls.php';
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
$tmp = sys_get_temp_dir() . '/hls-test-' . bin2hex(random_bytes(4));
$videoDir = "$tmp/videos";
$hlsRoot = "$tmp/hls";
mkdir($videoDir, 0700, true);
mkdir($hlsRoot, 0700, true);

$pdo->exec('DELETE FROM talent_posts');
$pdo->exec("DELETE FROM users WHERE email LIKE 'hls-test-%@test.local'");
$pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES ('hls-test-pro@test.local', '5550003030', 'x', 'Hls Test', 'MASTER')")->execute();
$pro = (int)$pdo->lastInsertId();
$post = static function (string $state, bool $withFile = true, string $media = 'VIDEO') use ($pdo, $pro, $videoDir): array {
    $file = $media === 'VIDEO' ? bin2hex(random_bytes(16)) . '.mp4' : null;
    if ($file !== null && $withFile) {
        file_put_contents("$videoDir/$file", 'not a real video');
    }
    $pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description, video_filename, media_type, hls_state) VALUES (:u, '@hls', 'Başlık', 'd', :f, :m, :s)")
        ->execute([':u' => $pro, ':f' => $file, ':m' => $media, ':s' => $state]);
    return ['id' => (int)$pdo->lastInsertId(), 'video_filename' => $file];
};
$state = static fn(int $id): array => $pdo->query("SELECT hls_state, hls_dir, hls_attempts FROM talent_posts WHERE id = $id")->fetch(PDO::FETCH_ASSOC);
$probe1080 = static fn(string $path): array => ['width' => 1080, 'height' => 1920, 'duration_ms' => 20000];
/** Writes what ffmpeg would: a playlist and two segments for the rendition. */
$fakeEncode = static function (string $in, string $outDir, array $r): bool {
    file_put_contents("$outDir/{$r['name']}.m3u8", "#EXTM3U\n#EXTINF:4,\n{$r['name']}_000.ts\n#EXT-X-ENDLIST\n");
    file_put_contents("$outDir/{$r['name']}_000.ts", 'seg');
    file_put_contents("$outDir/{$r['name']}_001.ts", 'seg');
    return true;
};

// --- Queue ---
$a = $post('PENDING');
$b = $post('PENDING');
$none = $post('NONE');
check('only queued posts are picked, oldest first', array_map('intval', array_column(hls_pending_posts($pdo, 10), 'id')) === [$a['id'], $b['id']]);
check('the limit is respected', count(hls_pending_posts($pdo, 1)) === 1);

// --- Success ---
check('a queued post converts', hls_transcode_post($pdo, $a, $videoDir, $hlsRoot, $probe1080, $fakeEncode) === 'READY');
$sa = $state($a['id']);
check('it is READY with a folder', $sa['hls_state'] === 'READY' && hls_valid_dir($sa['hls_dir']));
$out = $hlsRoot . '/' . $sa['hls_dir'];
check('both renditions and the master playlist are on disk', is_file("$out/master.m3u8") && is_file("$out/720p.m3u8") && is_file("$out/480p.m3u8") && is_file("$out/480p_001.ts"));
check('the master playlist lists them', str_contains((string)file_get_contents("$out/master.m3u8"), '720p.m3u8') && str_contains((string)file_get_contents("$out/master.m3u8"), 'RESOLUTION=270x480'));
check('it is no longer in the queue', array_map('intval', array_column(hls_pending_posts($pdo, 10), 'id')) === [$b['id']]);

// --- Failure: retried, then given up; nothing left on disk ---
$broken = static fn(string $in, string $outDir, array $r): bool => false;
$before = count(glob("$hlsRoot/*") ?: []);
check('a failed run goes back to the queue', hls_transcode_post($pdo, $b, $videoDir, $hlsRoot, $probe1080, $broken) === 'PENDING' && (int)$state($b['id'])['hls_attempts'] === 1);
check('and leaves no half-made folder', count(glob("$hlsRoot/*") ?: []) === $before);
check('the second failure is still retried', hls_transcode_post($pdo, $b, $videoDir, $hlsRoot, $probe1080, $broken) === 'PENDING'
    && $state($b['id'])['hls_state'] === 'PENDING' && (int)$state($b['id'])['hls_attempts'] === 2);
check('the third failure gives up', hls_transcode_post($pdo, $b, $videoDir, $hlsRoot, $probe1080, $broken) === 'FAILED'
    && $state($b['id'])['hls_state'] === 'FAILED' && (int)$state($b['id'])['hls_attempts'] === 3 && $state($b['id'])['hls_dir'] === null);
check('a failed post is not picked again', hls_pending_posts($pdo, 10) === []);
// An encoder that claims success but wrote nothing is a failure too.
$c = $post('PENDING');
check('"success" without files is a failure', hls_transcode_post($pdo, $c, $videoDir, $hlsRoot, $probe1080, static fn(): bool => true) === 'PENDING');
check('a source that cannot be measured is a failure', hls_transcode_post($pdo, $c, $videoDir, $hlsRoot, static fn(): ?array => null, $fakeEncode) === 'PENDING');

// --- Nothing to convert ---
$gone = $post('PENDING', false);
check('a post whose file is missing leaves the queue for good', hls_transcode_post($pdo, $gone, $videoDir, $hlsRoot, $probe1080, $fakeEncode) === 'SKIPPED' && $state($gone['id'])['hls_state'] === 'FAILED');
$photo = $post('PENDING', false, 'PHOTO');
check('a photo post leaves the queue', hls_transcode_post($pdo, $photo, $videoDir, $hlsRoot, $probe1080, $fakeEncode) === 'SKIPPED' && $state($photo['id'])['hls_state'] === 'NONE');

// --- Deleted while converting: the result is thrown away ---
$d = $post('PENDING');
$deleteMidway = static function (string $in, string $outDir, array $r) use ($pdo, $d, $fakeEncode): bool {
    $pdo->exec("UPDATE talent_posts SET hls_state = 'NONE' WHERE id = {$d['id']}");
    return $fakeEncode($in, $outDir, $r);
};
$before = count(glob("$hlsRoot/*") ?: []);
check('a post that left the queue meanwhile is not marked ready', hls_transcode_post($pdo, $d, $videoDir, $hlsRoot, $probe1080, $deleteMidway) === 'SKIPPED'
    && $state($d['id'])['hls_dir'] === null && count(glob("$hlsRoot/*") ?: []) === $before);

// --- Small source: one stream, never upscaled ---
$e = $post('PENDING');
hls_transcode_post($pdo, $e, $videoDir, $hlsRoot, static fn(): array => ['width' => 480, 'height' => 854], $fakeEncode);
$eo = $hlsRoot . '/' . $state($e['id'])['hls_dir'];
check('an 854-tall source gets both renditions', is_file("$eo/720p.m3u8") && is_file("$eo/480p.m3u8"));
$f = $post('PENDING');
hls_transcode_post($pdo, $f, $videoDir, $hlsRoot, static fn(): array => ['width' => 320, 'height' => 240], $fakeEncode);
$fo = $hlsRoot . '/' . $state($f['id'])['hls_dir'];
check('a 240-tall source gets one stream at its own size, never upscaled', is_file("$fo/240p.m3u8") && !is_file("$fo/480p.m3u8")
    && substr_count((string)file_get_contents("$fo/master.m3u8"), '#EXT-X-STREAM-INF') === 1);

// --- Feed (server has USTANOMI_HLS=1) ---
$raw = @file_get_contents("$base/api/talent_feed.php?scope=foryou");
$byId = array_column(json_decode((string)$raw, true)['talents'] ?? [], null, 'id');
check('the feed answers', isset($byId[$a['id']], $byId[$b['id']]));
check('a ready post carries hlsUrl next to videoUrl', str_ends_with((string)($byId[$a['id']]['hlsUrl'] ?? ''), '/uploads/hls/' . $sa['hls_dir'] . '/master.m3u8')
    && str_contains((string)($byId[$a['id']]['videoUrl'] ?? ''), '/uploads/videos/'));
check('failed, pending and unqueued posts have no hlsUrl but still play', array_key_exists('hlsUrl', $byId[$b['id']]) && $byId[$b['id']]['hlsUrl'] === null
    && $byId[$none['id']]['hlsUrl'] === null && $byId[$c['id']]['hlsUrl'] === null && (string)$byId[$b['id']]['videoUrl'] !== '');

// --- Older videos: backfill and retry ---
$pdo->exec('DELETE FROM talent_posts');
$old1 = $post('NONE');
$old2 = $post('NONE');
$old3 = $post('NONE');
$oldPhoto = $post('NONE', false, 'PHOTO');
$oldHidden = $post('NONE');
$pdo->exec("UPDATE talent_posts SET moderation_state = 'HIDDEN' WHERE id = {$oldHidden['id']}");
check('backfill queues the newest first, up to the limit', hls_queue_backfill($pdo, 2) === 2
    && $state($old3['id'])['hls_state'] === 'PENDING' && $state($old2['id'])['hls_state'] === 'PENDING' && $state($old1['id'])['hls_state'] === 'NONE');
check('the next run takes the rest and nothing else', hls_queue_backfill($pdo, 50) === 1 && hls_queue_backfill($pdo, 50) === 0);
check('photo and hidden posts are never queued', $state($oldPhoto['id'])['hls_state'] === 'NONE' && $state($oldHidden['id'])['hls_state'] === 'NONE');
hls_transcode_post($pdo, $old1, $videoDir, $hlsRoot, $probe1080, $fakeEncode);
foreach ([1, 2, 3] as $_) {
    hls_transcode_post($pdo, $old2, $videoDir, $hlsRoot, $probe1080, $broken);
}
$counts = hls_state_counts($pdo);
check('state counts for the admin page', $counts['ready'] === 1 && $counts['pending'] === 1 && $counts['failed'] === 1 && $counts['notQueued'] === 0 && $counts['enabled'] === true);
check('a finished post is not queued again by backfill', hls_queue_backfill($pdo, 50) === 0 && $state($old1['id'])['hls_state'] === 'READY');
check('retry gives failed posts three fresh attempts', hls_requeue_failed($pdo, 50) === 1
    && $state($old2['id'])['hls_state'] === 'PENDING' && (int)$state($old2['id'])['hls_attempts'] === 0);
check('retry touches nothing else', hls_requeue_failed($pdo, 50) === 0 && $state($old1['id'])['hls_state'] === 'READY');
@unlink("$videoDir/" . $old3['video_filename']);
hls_transcode_post($pdo, $old3, $videoDir, $hlsRoot, $probe1080, $fakeEncode);
check('a video whose file is gone is not offered to backfill again', $state($old3['id'])['hls_state'] === 'FAILED' && hls_queue_backfill($pdo, 50) === 0);

// cleanup
$pdo->exec('DELETE FROM talent_posts');
$pdo->exec("DELETE FROM users WHERE email LIKE 'hls-test-%@test.local'");
foreach (glob("$hlsRoot/*/*") ?: [] as $f) {
    @unlink($f);
}
foreach (glob("$hlsRoot/*") ?: [] as $dd) {
    @rmdir($dd);
}
foreach (glob("$videoDir/*") ?: [] as $f) {
    @unlink($f);
}
@rmdir($hlsRoot);
@rmdir($videoDir);
@rmdir($tmp);
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
