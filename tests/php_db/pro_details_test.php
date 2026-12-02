<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: a pro's working hours and price menu
 * (api/pro_showcase.php action=update_details, shown by api/social.php
 * action=profile). Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/pro_details_test.php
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
    $jar = sys_get_temp_dir() . "/prodet-test-$name.jar";
    @unlink($jar);
    call($jar, 'POST', "$base/api/session_refresh.php", ['refreshToken' => auth_session_issue($pdo, $userId, 'test')]);
    return [$jar, ['X-CSRF-Token: ' . (string)(call($jar, 'GET', "$base/api/csrf.php")['body']['csrf_token'] ?? '')]];
}

$pdo->exec("DELETE FROM users WHERE email LIKE 'prodet-test-%@test.local'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket IN ('pro_details', 'session_refresh')");
$mk = static function (string $tag, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550005555', 'x', 'ProDet Test', :r)")->execute([':e' => "prodet-test-$tag@test.local", ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$pro = $mk('pro', 'MASTER');
$bare = $mk('bare', 'MASTER');   // pro without a social profile
$cust = $mk('cust', 'CUSTOMER');
$pdo->prepare("INSERT INTO pro_social_profiles (user_id, handle, profession_title, city, district) VALUES (:u, 'prodettestusta', 'Elektrikçi', 'Ankara', 'Çankaya')")->execute([':u' => $pro]);
[$jarP, $hP] = sign_in($pdo, $base, $pro, 'p');
[$jarB, $hB] = sign_in($pdo, $base, $bare, 'b');
[$jarC, $hC] = sign_in($pdo, $base, $cust, 'c');
$url = "$base/api/pro_showcase.php";
$profile = static fn(string $jar): array => call($jar, 'GET', "$base/api/social.php?action=profile&handle=prodettestusta")['body']['profile'] ?? [];

// --- Defaults before any edit ---
$p0 = $profile($jarC);
check('profile shows default hours and an empty menu', ($p0['openHour'] ?? null) === 8 && ($p0['closeHour'] ?? null) === 20 && ($p0['priceMenu'] ?? null) === [] && ($p0['availabilityMode'] ?? '') === 'AUTO');
check('profile reports openNow as a bool', is_bool($p0['openNow'] ?? null));

// --- Save ---
$menu = [
    ['title' => 'Priz montajı', 'priceTl' => 350, 'pricingType' => 'FIXED'],
    ['title' => 'Pano yenileme <b>', 'priceTl' => 4500.5, 'pricingType' => 'STARTING_FROM', 'durationLabel' => '1 gün'],
];
$save = call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 9, 'closeHour' => 18, 'priceMenu' => $menu], $hP);
check('save ok', $save['code'] === 200 && ($save['body']['openHour'] ?? 0) === 9 && count($save['body']['priceMenu'] ?? []) === 2);
$p1 = $profile($jarC);
check('customer sees the new hours', ($p1['openHour'] ?? 0) === 9 && ($p1['closeHour'] ?? 0) === 18);
check('customer sees the menu with prices', ($p1['priceMenu'][0]['title'] ?? '') === 'Priz montajı' && (float)($p1['priceMenu'][0]['priceTl'] ?? 0) === 350.0 && ($p1['priceMenu'][1]['pricingType'] ?? '') === 'STARTING_FROM' && ($p1['priceMenu'][1]['durationLabel'] ?? '') === '1 gün');
check('angle brackets never reach the output', ($p1['priceMenu'][1]['title'] ?? '') === 'Pano yenileme b');
call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 9, 'closeHour' => 18, 'priceMenu' => [['title' => 'Boya & badana', 'priceTl' => 100]]], $hP);
$amp = $profile($jarC)['priceMenu'][0]['title'] ?? '';
call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 9, 'closeHour' => 18, 'priceMenu' => [['title' => $amp, 'priceTl' => 100]]], $hP);
check('an ampersand survives a load-and-save round trip unchanged', ($profile($jarC)['priceMenu'][0]['title'] ?? '') === 'Boya & badana');
call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 9, 'closeHour' => 18, 'priceMenu' => $menu], $hP);
$row = $pdo->query("SELECT profession_title, city, district, handle FROM pro_social_profiles WHERE user_id = $pro")->fetch();
check('title, city, district and handle are untouched', $row === ['profession_title' => 'Elektrikçi', 'city' => 'Ankara', 'district' => 'Çankaya', 'handle' => 'prodettestusta']);

// --- Closed mode ---
call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'CLOSED', 'openHour' => 9, 'closeHour' => 18, 'priceMenu' => $menu], $hP);
check('CLOSED mode reports not open', ($profile($jarC)['openNow'] ?? null) === false);
call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'ON_DUTY_24_7', 'openHour' => 9, 'closeHour' => 18, 'priceMenu' => []], $hP);
$p2 = $profile($jarC);
check('24/7 mode reports open; empty menu clears it', ($p2['openNow'] ?? null) === true && ($p2['priceMenu'] ?? null) === []);

// --- Rejected input: nothing stored ---
$bad1 = call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 20, 'closeHour' => 8, 'priceMenu' => []], $hP);
check('close before open rejected (400)', $bad1['code'] === 400 && isset($bad1['body']['errors']['hours']));
$bad2 = call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 8, 'closeHour' => 20, 'priceMenu' => [['title' => '', 'priceTl' => 5]]], $hP);
check('bad menu row rejected (400)', $bad2['code'] === 400 && isset($bad2['body']['errors']['priceMenu']));
$bad3 = call($jarP, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 8, 'closeHour' => 20, 'priceMenu' => array_fill(0, 13, ['title' => 'A', 'priceTl' => 1])], $hP);
check('13 rows rejected (400)', $bad3['code'] === 400);
check('rejected saves changed nothing', ($profile($jarC)['availabilityMode'] ?? '') === 'ON_DUTY_24_7');

// --- Who may save ---
check('customer cannot save (403)', call($jarC, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 8, 'closeHour' => 20, 'priceMenu' => []], $hC)['code'] === 403);
$nb = call($jarB, 'POST', $url, ['action' => 'update_details', 'availabilityMode' => 'AUTO', 'openHour' => 8, 'closeHour' => 20, 'priceMenu' => []], $hB);
check('pro without a profile gets 409, no row is created', $nb['code'] === 409 && (int)$pdo->query("SELECT COUNT(*) FROM pro_social_profiles WHERE user_id = $bare")->fetchColumn() === 0);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
