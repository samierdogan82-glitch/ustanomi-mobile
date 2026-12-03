<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: every account has a handle (users.handle), not only
 * pros (api/me.php, includes/social.php user_handle_*). Skips cleanly
 * (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/user_handle_test.php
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
    $jar = sys_get_temp_dir() . "/uhandle-test-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}

$pdo->exec("DELETE FROM users WHERE email LIKE 'uhandle-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('update_profile', 'session_refresh')");
$mk = static function (string $tag, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550006666', 'x', 'Handle Test', :r)")->execute([':e' => "uhandle-test-$tag@test.local", ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$col = static function (string $sql, array $p = []) use ($pdo) {
    $q = $pdo->prepare($sql);
    $q->execute($p);
    return $q->fetchColumn();
};
$cust  = $mk('cust', 'CUSTOMER');
$cust2 = $mk('cust2', 'CUSTOMER');
$squat = $mk('squat', 'CUSTOMER');
$cust3 = $mk('cust3', 'CUSTOMER');
$pro   = $mk('pro', 'MASTER');
// A pro row from before the two columns were kept equal: users.handle is NULL.
$pdo->prepare("INSERT INTO pro_social_profiles (user_id, handle, profession_title, city, district) VALUES (:u, 'uhandletestpro', 'Elektrikçi', 'Ankara', 'Çankaya')")->execute([':u' => $pro]);
// A post the customer made before handles existed for customers.
$pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description) VALUES (:u, :h, 't', 'd')")->execute([':u' => $cust, ':h' => 'uzman_' . $cust]);
// Someone already holds the handle cust3 would be given.
$pdo->prepare('UPDATE users SET handle = :h WHERE id = :u')->execute([':h' => 'kullanici_' . $cust3, ':u' => $squat]);

[$jarC, $hC]   = sign_in($pdo, $base, $cust, 'c');
[$jarC2, $hC2] = sign_in($pdo, $base, $cust2, 'c2');
[$jarC3]       = sign_in($pdo, $base, $cust3, 'c3');
[$jarP, $hP]   = sign_in($pdo, $base, $pro, 'p');
$me = "$base/api/me.php";

// --- A customer gets a handle the first time the profile is read ---
$u = call($jarC, 'GET', $me)['body']['user'] ?? [];
check('customer is given a handle', ($u['handle'] ?? null) === '@kullanici_' . $cust);
check('the handle is stored on the account', $col('SELECT handle FROM users WHERE id = :u', [':u' => $cust]) === 'kullanici_' . $cust);
check('older posts carry the new handle', $col('SELECT pro_handle FROM talent_posts WHERE author_user_id = :u', [':u' => $cust]) === 'kullanici_' . $cust);
check('reading again keeps the same handle', (call($jarC, 'GET', $me)['body']['user']['handle'] ?? null) === '@kullanici_' . $cust);

$u3 = (string)(call($jarC3, 'GET', $me)['body']['user']['handle'] ?? '');
check('a taken default gets a suffix', preg_match('/^@kullanici_' . $cust3 . '_[0-9a-f]{4}$/', $u3) === 1);

// --- A customer picks a handle and a city ---
$r = call($jarC, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test', 'handle' => '@Uhandle_Musteri', 'city' => 'İzmir'], $hC);
check('customer changes handle and city', $r['code'] === 200 && ($r['body']['user']['handle'] ?? null) === '@uhandle_musteri' && ($r['body']['user']['city'] ?? null) === 'İzmir');
check('posts follow the rename', $col('SELECT pro_handle FROM talent_posts WHERE author_user_id = :u', [':u' => $cust]) === 'uhandle_musteri');
$r = call($jarC, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test'], $hC);
check('an update without a handle leaves it', $r['code'] === 200 && ($r['body']['user']['handle'] ?? null) === '@uhandle_musteri' && ($r['body']['user']['city'] ?? null) === 'İzmir');
$r = call($jarC, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test', 'handle' => 'a.b'], $hC);
check('a bad handle is rejected', $r['code'] === 400 && isset($r['body']['errors']['handle']));

// --- Handles are unique across customers and pros ---
$r = call($jarC2, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test', 'handle' => 'uhandle_musteri'], $hC2);
check("another customer's handle is refused", $r['code'] === 409);
$r = call($jarC2, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test', 'handle' => 'uhandletestpro'], $hC2);
check("a pro's handle is refused (even before it was copied)", $r['code'] === 409);
check('the refused account kept no handle', $col('SELECT handle FROM users WHERE id = :u', [':u' => $cust2]) === null);

// --- A pro's handle lives on both rows ---
$u = call($jarP, 'GET', $me)['body']['user'] ?? [];
check('pro keeps the profile handle', ($u['handle'] ?? null) === '@uhandletestpro' && ($u['city'] ?? null) === 'Ankara');
check('reading copied it to the account', $col('SELECT handle FROM users WHERE id = :u', [':u' => $pro]) === 'uhandletestpro');
$r = call($jarP, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test', 'handle' => 'uhandle_musteri'], $hP);
check("a pro cannot take a customer's handle", $r['code'] === 409);
$r = call($jarP, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test', 'handle' => 'uhandletestpro2', 'city' => 'Bursa'], $hP);
check('pro changes handle and city', $r['code'] === 200 && ($r['body']['user']['handle'] ?? null) === '@uhandletestpro2' && ($r['body']['user']['city'] ?? null) === 'Bursa');
$row = $pdo->query("SELECT u.handle, u.city, sp.handle AS ph, sp.city AS pc FROM users u JOIN pro_social_profiles sp ON sp.user_id = u.id WHERE u.id = $pro")->fetch();
check('both rows hold the same handle and city', $row['handle'] === 'uhandletestpro2' && $row['ph'] === 'uhandletestpro2' && $row['city'] === 'Bursa' && $row['pc'] === 'Bursa');
$r = call($jarC2, 'POST', $me, ['action' => 'update_profile', 'fullName' => 'Handle Test', 'handle' => 'uhandletestpro'], $hC2);
check('the handle the pro left is free again', $r['code'] === 200 && ($r['body']['user']['handle'] ?? null) === '@uhandletestpro');

$pdo->exec("DELETE FROM users WHERE email LIKE 'uhandle-test-%@test.local'");
echo PHP_EOL . ($failures === 0 ? 'ALL PASSED' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
