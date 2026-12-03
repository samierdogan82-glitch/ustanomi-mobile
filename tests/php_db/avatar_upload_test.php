<?php
declare(strict_types=1);

/**
 * api/avatar_upload.php over HTTP, signed in with the store-review phone.
 *   AVATAR_GD_BASE_URL (default http://127.0.0.1:8097): a server WITH GD —
 *     upload re-encodes (EXIF/GPS gone in the served file), me.php returns
 *     avatarUrl, a non-image is refused, action=remove clears it.
 *   AVATAR_NOGD_BASE_URL (default: T1_BASE_URL, else http://127.0.0.1:8099):
 *     a server WITHOUT GD — the upload is refused with 503 (fail-closed:
 *     never store the raw photo). CI starts one with
 *     `-d disable_functions=imagecreatefromstring`.
 * Skips unless AVATAR_GD_BASE_URL is set: both servers have to be started
 * for it on purpose.
 * The test itself needs GD to build the fixture JPEG. Skips cleanly without
 * a local MySQL / review phone / GD.
 *
 * Run: php -d extension=gd tests/php_db/avatar_upload_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/consent.php';

load_env_file();
$phone = trim(explode(',', (string)getenv('USTANOMI_REVIEW_PHONES'))[0]);
$code = (string)getenv('USTANOMI_REVIEW_OTP');
if ((string)getenv('AVATAR_GD_BASE_URL') === '') {
    echo "SKIPPED: needs AVATAR_GD_BASE_URL (a server with GD) and a second server without GD." . PHP_EOL;
    exit(0);
}
if (!in_array(getenv('DB_HOST') ?: '', ['127.0.0.1', 'localhost', '::1'], true) || $phone === '' || $code === ''
    || !function_exists('imagecreatefromstring')) {
    echo "SKIPPED: needs a local DB, the review phone and GD (expected in CI).\n";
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

function req(string $jar, string $method, string $url, mixed $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_CUSTOMREQUEST => $method, CURLOPT_HTTPHEADER => $headers, CURLOPT_TIMEOUT => 15,
    ]);
    if (is_array($body) && !isset($body['__json'])) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, $body); // multipart
    } elseif (is_array($body)) {
        unset($body['__json']);
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
        curl_setopt($ch, CURLOPT_HTTPHEADER, array_merge(['Content-Type: application/json'], $headers));
    }
    $raw = curl_exec($ch);
    $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    $json = is_string($raw) ? json_decode($raw, true) : null;
    return ['status' => $status, 'raw' => is_string($raw) ? $raw : '', 'body' => is_array($json) ? $json : []];
}

function signIn(string $base, string $jar, string $phone, string $code): array
{
    @unlink($jar);
    $csrf = (string)(req($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '');
    $h = ['X-CSRF-Token: ' . $csrf];
    req($jar, 'POST', "$base/api/send_otp.php", ['__json' => 1, 'phone' => $phone, 'purpose' => 'login'], $h);
    $v = req($jar, 'POST', "$base/api/verify_otp.php",
        ['__json' => 1, 'phone' => $phone, 'otp' => $code, 'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION], $h);
    // Signing in starts a new session, so the token fetched before it is no longer valid.
    $h = ['X-CSRF-Token: ' . (string)(req($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')];
    return [(int)($v['body']['userId'] ?? 0), $h];
}

$pdo = db();
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('send_otp', 'verify_otp', 'avatar_upload') AND subject LIKE 'ip:127.0.0.1%'");
$dir = sys_get_temp_dir() . '/avatar-upload-test';
@mkdir($dir, 0777, true);

// Fixture: a 1200x800 JPEG carrying an EXIF block with a GPS-like marker.
$img = imagecreatetruecolor(1200, 800);
imagefilledrectangle($img, 0, 0, 1199, 799, imagecolorallocate($img, 30, 140, 200));
ob_start();
imagejpeg($img, null, 90);
$jpeg = (string)ob_get_clean();
$payload = "Exif\0\0GPSTEST-41.0082N";
$withExif = substr($jpeg, 0, 2) . "\xFF\xE1" . pack('n', strlen($payload) + 2) . $payload . substr($jpeg, 2);
file_put_contents("$dir/photo.jpg", $withExif);
file_put_contents("$dir/fake.jpg", "<?php echo 'not an image';");

$gdBase = (string)getenv('AVATAR_GD_BASE_URL');
$jar = "$dir/gd.jar";
[$me, $h] = signIn($gdBase, $jar, $phone, $code);
check('signed in on the GD server', $me > 0);

try {
    $up = req($jar, 'POST', "$gdBase/api/avatar_upload.php",
        ['avatar' => new CURLFile("$dir/photo.jpg", 'image/jpeg', 'photo.jpg')], $h);
    $url = (string)($up['body']['avatarUrl'] ?? '');
    check('upload accepted (200, avatarUrl)', $up['status'] === 200 && $url !== '');
    $stored = $pdo->query("SELECT avatar_path FROM users WHERE id = $me")->fetchColumn();
    check('users.avatar_path is a random .jpg name', is_string($stored) && preg_match('/^[a-f0-9]{32}\.jpg$/', $stored) === 1);
    $file = __DIR__ . '/../../uploads/avatars/' . (string)$stored;
    $bytes = is_file($file) ? (string)file_get_contents($file) : '';
    check('stored file is a JPEG', str_starts_with($bytes, "\xFF\xD8\xFF"));
    check('EXIF/GPS marker not in the stored file', $bytes !== '' && !str_contains($bytes, 'GPSTEST'));
    $dims = $bytes !== '' ? getimagesizefromstring($bytes) : false;
    check('stored photo is at most 512px', $dims !== false && max($dims[0], $dims[1]) === 512);
    $meUser = req($jar, 'GET', "$gdBase/api/me.php")['body']['user'] ?? [];
    check('me.php returns the avatarUrl', ($meUser['avatarUrl'] ?? null) === $url);

    $fake = req($jar, 'POST', "$gdBase/api/avatar_upload.php",
        ['avatar' => new CURLFile("$dir/fake.jpg", 'image/jpeg', 'fake.jpg')], $h);
    check('non-image named .jpg is refused (400)', $fake['status'] === 400);

    $second = req($jar, 'POST', "$gdBase/api/avatar_upload.php",
        ['avatar' => new CURLFile("$dir/photo.jpg", 'image/jpeg', 'photo.jpg')], $h);
    clearstatcache(); // is_file() above was cached
    check('a new photo replaces the old file (HTTP ' . $second['status'] . ', old file ' . (is_file($file) ? 'kept' : 'gone') . ')',
        $second['status'] === 200 && !is_file($file));
    $stored = (string)$pdo->query("SELECT avatar_path FROM users WHERE id = $me")->fetchColumn();

    $rm = req($jar, 'POST', "$gdBase/api/avatar_upload.php", ['__json' => 1, 'action' => 'remove'], $h);
    clearstatcache();
    check('remove clears the photo', $rm['status'] === 200
        && $pdo->query("SELECT avatar_path FROM users WHERE id = $me")->fetchColumn() === null
        && !is_file(__DIR__ . '/../../uploads/avatars/' . $stored));
} finally {
    $path = $pdo->query("SELECT avatar_path FROM users WHERE id = $me")->fetchColumn();
    if (is_string($path) && $path !== '') {
        @unlink(__DIR__ . '/../../uploads/avatars/' . $path);
    }
    $pdo->exec("UPDATE users SET avatar_path = NULL WHERE id = $me");
}

// The regular local server runs without GD: fail-closed.
$plainBase = getenv('AVATAR_NOGD_BASE_URL') ?: (getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099');
$jar2 = "$dir/plain.jar";
[$me2, $h2] = signIn($plainBase, $jar2, $phone, $code);
$noGd = req($jar2, 'POST', "$plainBase/api/avatar_upload.php",
    ['avatar' => new CURLFile("$dir/photo.jpg", 'image/jpeg', 'photo.jpg')], $h2);
check('server without GD refuses with 503', $me2 > 0 && $noGd['status'] === 503
    && ($noGd['body']['errorCode'] ?? '') === 'AVATAR_PROCESSING_UNAVAILABLE');
check('nothing stored without GD', $pdo->query("SELECT avatar_path FROM users WHERE id = $me2")->fetchColumn() === null);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
