<?php
declare(strict_types=1);
/**
 * Real DB+HTTP test for api/client_log.php (app crash reports).
 * Skips cleanly (exit 0) unless DB_HOST is local, so CI never breaks.
 *
 * Run: php tests/php_db/client_log_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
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
$baseUrl = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();
$pdo->exec("DELETE FROM crash_reports WHERE app_version LIKE '9.9.%'");
$pdo->exec("DELETE FROM rate_limits WHERE bucket = 'client_log'");

function post(string $url, string $body, string $method = 'POST'): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_POSTFIELDS => $body,
        CURLOPT_HTTPHEADER => ['Content-Type: application/json'], CURLOPT_TIMEOUT => 10]);
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['code' => $code, 'body' => json_decode($raw, true) ?: []];
}
$url = "$baseUrl/api/client_log.php";
$report = ['kind' => 'flutter', 'message' => 'Null check failed for ali@example.com', 'stack' => "#0 FeedScreen.build (feed.dart:10:5)", 'appVersion' => '9.9.1+1', 'platform' => 'android', 'osVersion' => 'Android 14'];

$r1 = post($url, (string)json_encode($report));
check('first report stored (200)', $r1['code'] === 200 && ($r1['body']['success'] ?? false) === true);
$r2 = post($url, (string)json_encode(['stack' => "#0 FeedScreen.build (feed.dart:11:9)"] + $report));
check('repeat accepted', $r2['code'] === 200);
$row = $pdo->query("SELECT occurrences, message, last_user_id FROM crash_reports WHERE app_version = '9.9.1+1'")->fetch();
check('repeat grouped into one row (occurrences 2)', $row !== false && (int)$row['occurrences'] === 2);
check('email scrubbed before storage', $row !== false && $row['message'] === 'Null check failed for <email>');
check('anonymous report has no user', $row !== false && $row['last_user_id'] === null);
post($url, (string)json_encode(['appVersion' => '9.9.2'] + $report));
check('new version is a new row', (int)$pdo->query("SELECT COUNT(*) FROM crash_reports WHERE app_version LIKE '9.9.%'")->fetchColumn() === 2);

check('invalid report rejected (422)', post($url, '{"kind":"nope","message":"x","appVersion":"1"}')['code'] === 422);
check('oversized body rejected (413)', post($url, (string)json_encode(['message' => str_repeat('x', 5000)] + $report))['code'] === 413);
check('GET rejected (405)', post($url, '', 'GET')['code'] === 405);

// 30 per 10 minutes per IP: 5 used above, so the 26th more hits the limit.
$codes = [];
for ($i = 0; $i < 26; $i++) {
    $codes[] = post($url, (string)json_encode($report))['code'];
}
check('rate limited after 30 reports (429)', end($codes) === 429 && !in_array(429, array_slice($codes, 0, 25), true));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
