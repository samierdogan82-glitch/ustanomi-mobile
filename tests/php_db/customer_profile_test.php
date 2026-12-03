<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: an account without a pro profile has a public profile
 * and can be followed (api/social.php action=profile / follow / followers).
 * Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/customer_profile_test.php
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
        CURLOPT_HTTPHEADER => array_merge(['Content-Type: application/json'], $headers), CURLOPT_TIMEOUT => 10]);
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
    $jar = sys_get_temp_dir() . "/cprofile-test-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}

$pdo->exec("DELETE FROM users WHERE email LIKE 'cprofile-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('social_toggle', 'session_refresh')");
$mk = static function (string $tag, string $role, string $handle, string $city = '') use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role, handle, city) VALUES (:e, '5550007777', 'x', :n, :r, :h, :c)")
        ->execute([':e' => "cprofile-test-$tag@test.local", ':n' => "Profil $tag", ':r' => $role, ':h' => $handle, ':c' => $city !== '' ? $city : null]);
    return (int)$pdo->lastInsertId();
};
$cust = $mk('cust', 'CUSTOMER', 'cprofiletestcust', 'İzmir');
$gone = $mk('gone', 'CUSTOMER', 'cprofiletestgone');
$fan  = $mk('fan', 'CUSTOMER', 'cprofiletestfan');
$pro  = $mk('pro', 'MASTER', 'cprofiletestpro', 'Ankara');
$pdo->prepare('UPDATE users SET is_suspended = 1 WHERE id = :u')->execute([':u' => $gone]);
$pdo->prepare("INSERT INTO pro_social_profiles (user_id, handle, profession_title, city, district) VALUES (:u, 'cprofiletestpro', 'Elektrikçi', 'Ankara', 'Çankaya')")->execute([':u' => $pro]);
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description) VALUES (:u, 'cprofiletestcust', 'Balkon bahçem', 'd')")->execute([':u' => $cust]);

$guest = sys_get_temp_dir() . '/cprofile-test-guest.jar';
@unlink($guest);
[$jarC, $hC] = sign_in($pdo, $base, $cust, 'c');
[$jarF, $hF] = sign_in($pdo, $base, $fan, 'f');
[$jarP, $hP] = sign_in($pdo, $base, $pro, 'p');
$url = "$base/api/social.php";
$profile = static fn(string $jar, string $handle): array => call($jar, 'GET', "$url?action=profile&handle=$handle");
$follow = static fn(string $jar, array $h, int $target, bool $on): array => call($jar, 'POST', $url, ['action' => 'follow', 'targetId' => $target, 'on' => $on], $h);

// --- A customer's public profile ---
$r = $profile($guest, 'cprofiletestcust');
$p = $r['body']['profile'] ?? [];
check('customer profile opens for a guest', $r['code'] === 200 && ($p['userId'] ?? 0) === $cust && ($p['handle'] ?? '') === '@cprofiletestcust');
check('it is marked as not a pro', ($p['isPro'] ?? null) === false && ($p['isVerifiedPro'] ?? null) === false);
check('no trade, prices or city are shown', ($p['professionTitle'] ?? null) === '' && ($p['city'] ?? null) === '' && ($p['priceMenu'] ?? null) === [] && ($p['openNow'] ?? null) === false);
check('the posts are listed', ($p['postsCount'] ?? 0) === 1 && (($r['body']['posts'][0]['skillTitle'] ?? '') === 'Balkon bahçem'));
check('nobody follows yet', ($p['followersCount'] ?? null) === 0 && ($p['isFollowing'] ?? null) === false);
check('an unknown handle is 404', $profile($guest, 'cprofiletestnobody')['code'] === 404);
check('a suspended account is 404', $profile($guest, 'cprofiletestgone')['code'] === 404);

// --- A pro's profile is unchanged ---
$pp = $profile($guest, 'cprofiletestpro')['body']['profile'] ?? [];
check('pro profile keeps its fields', ($pp['isPro'] ?? null) === true && ($pp['professionTitle'] ?? '') === 'Elektrikçi' && ($pp['city'] ?? '') === 'Ankara');

// --- Following a customer ---
$r = $follow($jarP, $hP, $cust, true);
check('a pro follows a customer', $r['code'] === 200);
$r = $follow($jarF, $hF, $cust, true);
check('a customer follows a customer', $r['code'] === 200);
$follow($jarF, $hF, $cust, true);
$p = $profile($jarF, 'cprofiletestcust')['body']['profile'] ?? [];
check('followers are counted once each', ($p['followersCount'] ?? null) === 2 && ($p['isFollowing'] ?? null) === true);
check('the owner sees the same count', (call($jarC, 'GET', "$base/api/me.php")['body']['user']['followersCount'] ?? null) === 2);
$people = call($jarC, 'GET', "$url?action=followers")['body']['people'] ?? [];
$handles = array_column($people, 'handle');
sort($handles);
check('the followers list shows handles for everyone', $handles === ['@cprofiletestfan', '@cprofiletestpro']);
$follow($jarF, $hF, $cust, false);
check('unfollow lowers the count', ($profile($guest, 'cprofiletestcust')['body']['profile']['followersCount'] ?? null) === 1);
check('nobody follows themselves', $follow($jarC, $hC, $cust, true)['code'] === 400);
check('a suspended account cannot be followed', $follow($jarF, $hF, $gone, true)['code'] === 404);
$r = $follow($jarF, $hF, $pro, true);
$pp = $profile($jarF, 'cprofiletestpro')['body']['profile'] ?? [];
check('following a pro still works', $r['code'] === 200 && ($pp['followersCount'] ?? null) === 1 && ($pp['isFollowing'] ?? null) === true);

// --- A block hides the profile ---
$r = call($jarC, 'POST', $url, ['action' => 'block', 'targetId' => $pro, 'on' => true], $hC);
check('the customer blocks the pro', $r['code'] === 200);
check('the blocked viewer gets 404', $profile($jarP, 'cprofiletestcust')['code'] === 404);
check('the block removed the follow', ($profile($guest, 'cprofiletestcust')['body']['profile']['followersCount'] ?? null) === 0);

$pdo->exec("DELETE FROM users WHERE email LIKE 'cprofile-test-%@test.local'");
echo PHP_EOL . ($failures === 0 ? 'ALL PASSED' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
