<?php
declare(strict_types=1);

if (!isset($pro, $cust, $pdo, $postId, $publicId) || getenv('USTANOMI_ENV') !== 'test'
    || !str_starts_with($base, 'http://127.0.0.1:')) {
    exit(2);
}
require_once __DIR__ . '/../../includes/video-hls.php';
require_once __DIR__ . '/../../includes/admin-security.php';

foreach ([null, ['platform'=>'INSTAGRAM_BUSINESS']] as $payload) {
    $blocked = call_api($pro, 'social_commerce_sync', $payload, 403);
    step('X11 no simulated import', $blocked['errorCode'] === 'SOCIAL_SYNC_DISABLED' && !$blocked['success']
        && !(int)$pdo->query('SELECT COUNT(*) FROM external_commerce_connections')->fetchColumn());
}

$root = dirname(__DIR__, 2) . '/uploads';
$fetch = static function (AppClient $user, string $path, int $expected, bool $range = false): string {
    $h = $user->handle('GET', $path);
    if ($range) {
        curl_setopt($h, CURLOPT_RANGE, '0-3');
    }
    $bytes = curl_exec($h);
    step("N03 media HTTP $expected " . pathinfo($path, PATHINFO_EXTENSION), curl_getinfo($h, CURLINFO_RESPONSE_CODE) === $expected);
    return (string)$bytes;
};

// Synthetic JPEG with an EXIF image description. No real device data.
ob_start();
imagejpeg(imagecreatetruecolor(24, 32));
$jpeg = ob_get_clean();
$tag = "N03_GPS_TEST\0";
$app1 = "Exif\0\0II" . pack('vVvvvVVV', 42, 8, 1, 270, 2, strlen($tag), 26, 0) . $tag;
$jpeg = substr($jpeg, 0, 2) . "\xff\xe1" . pack('n', strlen($app1)+2) . $app1 . substr($jpeg, 2);
$file = static fn() => new CURLStringFile($jpeg, 'test.jpg', 'image/jpeg');
$doc = call_api($cust, 'upload_document', ['doc_category'=>'LEAD_PHOTO', 'lead_id'=>$publicId, 'document'=>$file()], 201);
$copy = file_get_contents("$root/documents/" . $doc['stored_filename']);
step('N03 document re-encoded with updated hash', getimagesizefromstring($copy)[0] === 24 && !str_contains($copy,'Exif')
    && !str_contains($copy,$tag) && hash('sha256',$copy) === $doc['sha256_checksum']);
$story = call_api($pro, 'stories', ['media'=>$file()], 201)['story'];
$sid = (int)$story['id'];
$url = '/api/story_media.php?id=' . $sid;
$storyFile = $pdo->query("SELECT media_filename FROM pro_stories WHERE id=$sid")->fetchColumn();
$copy = $fetch($cust, $url, 200);
step('N03 story image stripped', $story['mediaUrl'] === $base . $url && !str_contains($copy,'Exif')
    && !str_contains($copy,$tag) && getimagesizefromstring($copy)[1] === 32);
$fetch($cust, '/uploads/stories/' . $storyFile, 403);
$pdo->exec("UPDATE pro_stories SET expires_at=UTC_TIMESTAMP() WHERE id=$sid");
$fetch($cust, $url, 404);
$fetch($pro, $url, 200); // own archive
$storyVideo = call_api($pro, 'stories', ['media'=>new CURLStringFile($clip, 'clip.mp4', 'video/mp4'), 'durationMs'=>1000], 201)['story'];
$bytes = $fetch($cust, '/api/story_media.php?id=' . $storyVideo['id'], 200);
step('N03 story video stripped', !str_contains($bytes, 'N03_TEST_LOCATION') && substr($bytes,4,4) === 'ftyp');

// Real moderator login in the isolated fixture, using a random TOTP secret.
$secret = random_bytes(20);
$password = bin2hex(random_bytes(16));
$email = 'moderator@test.local';
$pdo->prepare("INSERT INTO admin_users(email,password_hash,full_name,role,totp_secret_enc,totp_enabled,is_active)
    VALUES (?,?,'Test Moderator','MODERATOR',?,1,1)")
    ->execute([$email, password_hash($password, PASSWORD_DEFAULT), admin_encrypt_totp_secret($secret)]);
$mod = new AppClient($base);
call_api($mod, 'admin/auth', ['action'=>'login', 'email'=>$email, 'password'=>$password]);
call_api($mod, 'admin/auth', ['action'=>'totp', 'code'=>admin_totp_code($secret, time())]);
[, $me] = $mod->req('GET','/api/admin/auth.php?action=me');
$moderate = static function (string $type, int $target, string $decision) use ($pdo, $mod, $me, $cust, $pro): void {
    $pdo->prepare('INSERT INTO moderation_reports(reporter_user_id,target_type,target_id,target_owner_user_id) VALUES (?,?,?,?)')
        ->execute([$cust->id,$type,$target,$pro->id]);
    $h = $mod->handle('POST','/api/admin/moderation.php', ['action'=>'act','report_id'=>(int)$pdo->lastInsertId(),
        'reason'=>'Synthetic moderation test', 'decision'=>$decision]);
    curl_setopt($h, CURLOPT_HTTPHEADER, ['Content-Type: application/json','X-Admin-Csrf: ' . $me['csrf']]);
    $response = json_decode((string)curl_exec($h), true);
    step("N03 moderator $decision $type", curl_getinfo($h, CURLINFO_RESPONSE_CODE) === 200 && !empty($response['success']));
};
$moderate('STORY', $sid, 'delete');
$fetch($pro, $url, 404);
step('N03 story in quarantine', is_file("$root/_removed/stories/$storyFile"));

$post = $pdo->query("SELECT id,video_filename,poster_filename FROM talent_posts WHERE id=$postId")->fetch();
$pdo->exec("UPDATE talent_posts SET hls_state='PENDING' WHERE id=$postId");
step('N03 HLS encode', hls_transcode_post($pdo, $post, "$root/videos", "$root/hls") === 'READY');
$dir = $pdo->query("SELECT hls_dir FROM talent_posts WHERE id=$postId")->fetchColumn();
$paths = ['videos/' . $post['video_filename'], 'posters/' . $post['poster_filename']];
foreach (glob("$root/hls/$dir/*") as $part) {
    $paths[] = "hls/$dir/" . basename($part);
}
step('N03 master, variant and segment', count($paths) >= 5);
foreach ($paths as $path) {
    step('N03 active media byte range', strlen($fetch($cust, '/uploads/' . $path, 206, true)) === 4);
}
$pdo->exec("UPDATE talent_posts SET moderation_state='HIDDEN' WHERE id=$postId");
foreach ($paths as $path) {
    $fetch($cust, '/uploads/' . $path, 404); // file still on disk
}
$pdo->exec("UPDATE talent_posts SET moderation_state='VISIBLE' WHERE id=$postId");
$moderate('TALENT_POST', $postId, 'hide');
foreach ($paths as $path) {
    $fetch($cust, '/uploads/' . $path, 404);
    step('N03 quarantined after commit', is_file("$root/_removed/$path") && !file_exists("$root/$path"));
}
$fetch($cust, '/uploads/_removed/' . $paths[0], 403);
