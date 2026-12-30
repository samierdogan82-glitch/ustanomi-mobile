<?php
declare(strict_types=1);

// Run: php tests/php/photo_posts_test.php   (exit code 1 on failure)
// GD / pdo_sqlite parts are skipped when the extension is missing.

require_once __DIR__ . '/../../includes/photo-posts.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

function files_error(mixed $f): ?string
{
    try {
        normalize_photo_files($f);
        return null;
    } catch (RuntimeException $e) {
        return $e->getMessage();
    }
}

$col = static function (array $tmp, ?array $err = null): array {
    return [
        'name' => array_map(static fn($k) => "p$k.jpg", array_keys($tmp)),
        'type' => array_fill_keys(array_keys($tmp), 'image/jpeg'),
        'tmp_name' => $tmp,
        'error' => $err ?? array_fill_keys(array_keys($tmp), UPLOAD_ERR_OK),
        'size' => array_fill_keys(array_keys($tmp), 100),
    ];
};

// normalize_photo_files
$list = normalize_photo_files($col([2 => '/t/c', 0 => '/t/a', 1 => '/t/b']));
check('keeps photos[i] order', array_column($list, 'tmp_name') === ['/t/a', '/t/b', '/t/c']);
check('single file layout accepted', count(normalize_photo_files(['name' => 'a.jpg', 'type' => 'image/jpeg', 'tmp_name' => '/t/a', 'error' => 0, 'size' => 1])) === 1);
check('empty slots are skipped', count(normalize_photo_files($col(['/t/a', ''], [UPLOAD_ERR_OK, UPLOAD_ERR_NO_FILE]))) === 1);
check('no photos: error', files_error(null) === 'Lütfen en az bir fotoğraf seçin.');
check('only empty slots: error', files_error($col([''], [UPLOAD_ERR_NO_FILE])) === 'Lütfen en az bir fotoğraf seçin.');
check('11 photos: error', files_error($col(array_fill(0, 11, '/t/x'))) === 'En fazla 10 fotoğraf paylaşabilirsiniz.');
check('10 photos: ok', count(normalize_photo_files($col(array_fill(0, 10, '/t/x')))) === 10);
check('nested arrays rejected', files_error(['name' => [['a']], 'tmp_name' => [['x']], 'error' => [[0]], 'size' => [[1]], 'type' => [['']]]) === 'Geçersiz fotoğraf listesi.');

// photo_public_url
check('own file name gives a URL', str_ends_with((string)photo_public_url(str_repeat('a', 32) . '.jpg'), '/uploads/photos/' . str_repeat('a', 32) . '.jpg'));
check('path traversal rejected', photo_public_url('../../etc/passwd') === null);
check('other extensions rejected', photo_public_url(str_repeat('a', 32) . '.php') === null);
check('null stays null', photo_public_url(null) === null);

// Re-encoding (GD): large photos shrink to 1440 px, EXIF-free JPEG out.
if (function_exists('imagecreatefromstring')) {
    $img = imagecreatetruecolor(3000, 2000);
    ob_start();
    imagepng($img);
    $png = (string)ob_get_clean();
    $jpeg = avatar_reencode($png, USTANOMI_PHOTO_MAX_SIDE);
    $dims = $jpeg !== null ? getimagesizefromstring($jpeg) : false;
    check('re-encoded to JPEG', $jpeg !== null && str_starts_with($jpeg, "\xFF\xD8\xFF"));
    check('longest side capped at 1440', $dims !== false && $dims[0] === 1440 && $dims[1] === 960);
    check('avatar default still 512', ($a = avatar_reencode($png)) !== null && getimagesizefromstring($a)[0] === 512);
    check('garbage is refused', avatar_reencode('not an image', 1440) === null);
} else {
    echo "SKIPPED: GD not loaded (re-encode checks)\n";
}

// with_post_photos (pdo_sqlite stands in for MySQL)
if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('CREATE TABLE talent_post_photos (talent_post_id INT, position INT, filename TEXT, width INT, height INT)');
    $f = static fn(string $c): string => str_repeat($c, 32) . '.jpg';
    $pdo->exec("INSERT INTO talent_post_photos VALUES (5, 1, '{$f('b')}', 1, 1), (5, 0, '{$f('a')}', 1, 1), (6, 0, '../x', 1, 1)");
    $rows = with_post_photos($pdo, [['id' => 4], ['id' => 5], ['id' => 6]], [4 => 'VIDEO', 5 => 'PHOTO', 6 => 'PHOTO']);
    check('video post: no photos', $rows[0]['mediaType'] === 'VIDEO' && $rows[0]['photos'] === []);
    check('photo post: photos in position order', $rows[1]['mediaType'] === 'PHOTO' && count($rows[1]['photos']) === 2
        && str_ends_with($rows[1]['photos'][0], $f('a')) && str_ends_with($rows[1]['photos'][1], $f('b')));
    check('bad stored names never reach the client', $rows[2]['photos'] === []);
} else {
    echo "SKIPPED: pdo_sqlite not loaded (query checks)\n";
}

// Endpoint wiring (read the source)
$src = (string)file_get_contents(__DIR__ . '/../../api/talent_photo_upload.php');
check('CSRF, honeypot, rate limit, login', str_contains($src, 'require_valid_csrf($_POST)') && str_contains($src, 'enforce_honeypot_trap') && str_contains($src, "enforce_waf_rate_limit('talent_photo_upload'") && str_contains($src, 'require_authenticated_user('));
check('every photo validated and re-encoded before any write', strpos($src, 'validate_uploaded_photo(') < strpos($src, 'file_put_contents('));
check('re-encoded at the photo size', str_contains($src, 'avatar_reencode(validate_uploaded_photo($f, $i), USTANOMI_PHOTO_MAX_SIDE)'));
check('written files removed when the DB insert fails', substr_count($src, "array_map('unlink', \$written)") === 2);
check('stored as a PHOTO post', str_contains($src, '"PHOTO"'));
check('hashtags + mentions', str_contains($src, 'after_post_created('));
$feed = (string)file_get_contents(__DIR__ . '/../../api/talent_feed.php');
check('feed returns photos', str_contains($feed, 'with_post_photos('));
$soc = (string)file_get_contents(__DIR__ . '/../../api/social.php');
check('profile lists return photos', substr_count($soc, 'social_posts($pdo') >= 4);

exit($failures === 0 ? 0 : 1);
