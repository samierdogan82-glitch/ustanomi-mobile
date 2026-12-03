<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test: api/admin/users.php list returns follower and post
 * counters. Skips cleanly (exit 0) unless DB_HOST is local.
 *
 * Run: php tests/php_db/admin_user_counters_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, ADMIN_TOTP_KEY, T1_BASE_URL.
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/admin-security.php';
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

function call(string $jar, string $method, string $url, ?array $body = null): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_HTTPHEADER => ['Content-Type: application/json'], CURLOPT_TIMEOUT => 10]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}

$pdo->exec("DELETE FROM users WHERE email LIKE 'cnt-test-%@test.local'");
$pdo->exec("DELETE FROM admin_users WHERE email = 'cnt-test-admin@test.local'");
$secret = random_bytes(20);
$password = bin2hex(random_bytes(16));
$pdo->prepare("INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active) VALUES ('cnt-test-admin@test.local', :h, 'Cnt Test', 'SUPER_ADMIN', :s, 1, 1)")
    ->execute([':h' => password_hash($password, PASSWORD_DEFAULT), ':s' => admin_encrypt_totp_secret($secret)]);
$mk = static function (string $email, string $name, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550004444', 'x', :n, :r)")->execute([':e' => $email, ':n' => $name, ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$pro = $mk('cnt-test-pro@test.local', 'CntTest Usta', 'MASTER');
$cust = $mk('cnt-test-cust@test.local', 'CntTest Musteri', 'CUSTOMER');
$pdo->prepare("INSERT INTO pro_social_profiles (user_id, handle, profession_title, followers_count) VALUES (:u, '@cnttestusta', 'Boyacı', 5)")->execute([':u' => $pro]);
$ins = $pdo->prepare("INSERT INTO talent_posts (author_user_id, pro_handle, skill_title, description, moderation_state) VALUES (:u, '@cnttestusta', 't', 'd', :m)");
foreach (['VISIBLE', 'VISIBLE', 'HIDDEN', 'DELETED'] as $state) {
    $ins->execute([':u' => $pro, ':m' => $state]);
}

$jar = sys_get_temp_dir() . '/cnt-test.jar';
@unlink($jar);
call($jar, 'POST', "$base/api/admin/auth.php", ['action' => 'login', 'email' => 'cnt-test-admin@test.local', 'password' => $password]);
$totp = call($jar, 'POST', "$base/api/admin/auth.php", ['action' => 'totp', 'code' => admin_totp_code($secret, time())]);
check('admin logs in', ($totp['body']['success'] ?? false) === true);

$list = call($jar, 'GET', "$base/api/admin/users.php?action=list&q=CntTest");
$rows = array_column($list['body']['rows'] ?? [], null, 'id');
check('list ok with both users', $list['code'] === 200 && isset($rows[$pro], $rows[$cust]));
check('pro: followers from the social profile', ($rows[$pro]['followers_count'] ?? null) === 5);
check('pro: only visible posts counted (2 of 4)', ($rows[$pro]['posts_count'] ?? null) === 2);
check('customer without a profile: zeros', ($rows[$cust]['followers_count'] ?? null) === 0 && ($rows[$cust]['posts_count'] ?? null) === 0);
check('PII still masked in the list', !str_contains((string)($rows[$pro]['email'] ?? ''), 'cnt-test-pro@'));
$detail = call($jar, 'GET', "$base/api/admin/users.php?action=detail&id=$pro");
check('detail still works (counters default to 0 there)', $detail['code'] === 200 && ($detail['body']['user']['followers_count'] ?? null) === 0);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
