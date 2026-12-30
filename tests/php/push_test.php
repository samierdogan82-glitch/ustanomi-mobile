<?php

declare(strict_types=1);

// Run: php tests/php/push_test.php   (exit code 1 on failure)
// Queue and worker queries run on pdo_sqlite when available.

require_once __DIR__ . '/../../includes/notifications.php';
require_once __DIR__ . '/../../includes/push.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Service account and JWT ---
// Windows PHP builds need an explicit openssl.cnf to generate keys.
$keyOptions = ['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA];
$winConf = dirname(PHP_BINARY) . '/extras/ssl/openssl.cnf';
if (getenv('OPENSSL_CONF') === false && is_file($winConf)) {
    $keyOptions['config'] = $winConf;
}
$key = openssl_pkey_new($keyOptions);
openssl_pkey_export($key, $pem, null, $keyOptions);
$pub = openssl_pkey_get_details($key)['key'];
$tmp = tempnam(sys_get_temp_dir(), 'sa');
file_put_contents($tmp, json_encode(['type' => 'service_account', 'project_id' => 'ustanomi-test',
    'client_email' => 'push@ustanomi-test.iam.gserviceaccount.com', 'private_key' => $pem]));
$sa = fcm_service_account($tmp);
check('service account read, default token_uri', $sa !== null && $sa['token_uri'] === 'https://oauth2.googleapis.com/token');
file_put_contents($tmp, json_encode(['project_id' => 'x']));
check('incomplete service account rejected', fcm_service_account($tmp) === null);
check('missing file rejected', fcm_service_account($tmp . '.nope') === null);
unlink($tmp);

$jwt = fcm_jwt_assertion($sa, 1_800_000_000);
$parts = explode('.', $jwt);
$claims = json_decode(base64_decode(strtr($parts[1], '-_', '+/')), true);
check('jwt has three parts', count($parts) === 3);
check('jwt claims: issuer, scope, audience, one hour', $claims['iss'] === $sa['client_email']
    && $claims['scope'] === FCM_SCOPE && $claims['aud'] === $sa['token_uri'] && $claims['exp'] - $claims['iat'] === 3600);
$sig = base64_decode(strtr($parts[2], '-_', '+/') . str_repeat('=', (4 - strlen($parts[2]) % 4) % 4));
check('jwt signature verifies with the public key', openssl_verify($parts[0] . '.' . $parts[1], $sig, $pub, OPENSSL_ALGO_SHA256) === 1);

$seen = [];
$tok = fcm_access_token($sa, function (string $m, string $u, array $h, string $b) use (&$seen): array {
    $seen = [$m, $u, $b];
    return ['status' => 200, 'body' => '{"access_token":"ya29.abc","expires_in":3599}'];
}, 1_800_000_000);
parse_str($seen[2], $form);
check('access token traded with a jwt-bearer grant', $tok === 'ya29.abc' && $seen[0] === 'POST'
    && $form['grant_type'] === 'urn:ietf:params:oauth:grant-type:jwt-bearer' && substr_count($form['assertion'], '.') === 2);
$threw = false;
try {
    fcm_access_token($sa, fn() => ['status' => 400, 'body' => '{"error":"invalid_grant"}'], 1_800_000_000);
} catch (RuntimeException $e) {
    $threw = !str_contains($e->getMessage(), 'invalid_grant');
}
check('token failure throws without echoing the body', $threw);

// --- Message shape ---
$msg = fcm_message('tok123', ['id' => 7, 'notif_type' => 'NEW_MESSAGE', 'title' => 'Ali&#039;den mesaj', 'body' => 'Merhaba &amp; selam', 'deep_link' => '/messages/abc'], 3);
check('title/body unescaped for the lock screen', $msg['message']['notification'] === ['title' => "Ali'den mesaj", 'body' => 'Merhaba & selam']);
check('data carries id, type and link as strings', $msg['message']['data'] === ['notificationId' => '7', 'type' => 'NEW_MESSAGE', 'link' => '/messages/abc']);
check('badge and channel set', $msg['message']['apns']['payload']['aps']['badge'] === 3 && $msg['message']['android']['notification']['channel_id'] === 'ustanomi_default');

// --- Error classification ---
$fcmErr = fn(int $s, string $code, string $msg = '') => json_encode(['error' => ['code' => $s, 'message' => $msg,
    'details' => [['@type' => 'type.googleapis.com/google.firebase.fcm.v1.FcmError', 'errorCode' => $code]]]]);
check('200 ok', fcm_classify(200, '{}') === 'ok');
check('UNREGISTERED drops the token', fcm_classify(404, $fcmErr(404, 'UNREGISTERED')) === 'drop');
check('invalid registration token drops it', fcm_classify(400, $fcmErr(400, 'INVALID_ARGUMENT', 'The registration token is not a valid FCM registration token')) === 'drop');
check('other invalid argument is a failed message', fcm_classify(400, $fcmErr(400, 'INVALID_ARGUMENT', 'Invalid JSON payload')) === 'fail');
check('sender mismatch drops the token', fcm_classify(403, $fcmErr(403, 'SENDER_ID_MISMATCH')) === 'drop');
check('401 is our credentials', fcm_classify(401, '{}') === 'auth');
check('429, 503 and network error retry', fcm_classify(429, $fcmErr(429, 'QUOTA_EXCEEDED')) === 'retry'
    && fcm_classify(503, $fcmErr(503, 'UNAVAILABLE')) === 'retry' && fcm_classify(0, '') === 'retry');
check('backoff doubles: 1, 2, 4 minutes', push_backoff_s(1) === 60 && push_backoff_s(2) === 120 && push_backoff_s(3) === 240);

// --- Queue and worker ---
if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('CREATE TABLE users (id INTEGER PRIMARY KEY, is_active INT, notif_muted TEXT)');
    $pdo->exec('CREATE TABLE user_notifications (id INTEGER PRIMARY KEY, user_id INT, notif_type TEXT, title TEXT, body TEXT, deep_link TEXT, is_read INT DEFAULT 0)');
    $pdo->exec('CREATE TABLE device_push_tokens (id INTEGER PRIMARY KEY, user_id INT, platform TEXT, token TEXT UNIQUE)');
    $pdo->exec("CREATE TABLE push_outbox (id INTEGER PRIMARY KEY, notification_id INT, user_id INT, status TEXT DEFAULT 'PENDING',
        attempts INT DEFAULT 0, next_attempt_at TEXT, last_error TEXT, created_at TEXT, sent_at TEXT)");
    $pdo->exec("INSERT INTO users VALUES (1, 1, ''), (2, 1, ''), (3, 1, 'NEW_FOLLOWER'), (4, 0, '')");
    $pdo->exec("INSERT INTO device_push_tokens (user_id, platform, token) VALUES
        (1, 'ANDROID', 'tok-a1'), (1, 'IOS', 'tok-a2'), (3, 'ANDROID', 'tok-c'), (4, 'ANDROID', 'tok-d')");

    $count = fn(string $where = '1=1') => (int)$pdo->query("SELECT COUNT(*) FROM push_outbox WHERE $where")->fetchColumn();
    notify_user($pdo, 1, 'NEW_MESSAGE', 'Mesaj', 'Selam', '/messages/abc');
    check('a user with a device gets a queued push', $count('user_id = 1') === 1);
    notify_user($pdo, 2, 'NEW_MESSAGE', 'Mesaj', 'Selam', '/messages/abc');
    check('a user without a device: in-app only, no queue row', $count('user_id = 2') === 0
        && (int)$pdo->query('SELECT COUNT(*) FROM user_notifications WHERE user_id = 2')->fetchColumn() === 1);
    notify_user($pdo, 3, 'NEW_FOLLOWER', 'Takip', '', '/profile');
    check('a muted type is neither stored nor pushed', $count('user_id = 3') === 0);
    $pdo->beginTransaction();
    notify_user($pdo, 1, 'SYSTEM', 'Geri alınacak', '', '/profile');
    $pdo->rollBack();
    check('a rolled-back action pushes nothing', $count() === 1);

    $now = time();
    $calls = [];
    $script = [];
    $http = function (string $m, string $u, array $h, string $b) use (&$calls, &$script): array {
        $j = json_decode($b, true);
        $calls[] = ['url' => $u, 'auth' => $h[0], 'token' => $j['message']['token'], 'data' => $j['message']['data']];
        return array_shift($script) ?? ['status' => 200, 'body' => '{}'];
    };
    $tokenFetches = 0;
    $access = function () use (&$tokenFetches): string {
        $tokenFetches++;
        return 'ya29.t';
    };

    // Both devices of user 1: one fine, one dead.
    $script = [['status' => 200, 'body' => '{}'], ['status' => 404, 'body' => $fcmErr(404, 'UNREGISTERED')]];
    $s = push_process_batch($pdo, 'ustanomi-test', $access, $http, $now);
    check('worker sends to every device of the user', count($calls) === 2 && $calls[0]['url'] === 'https://fcm.googleapis.com/v1/projects/ustanomi-test/messages:send'
        && $calls[0]['auth'] === 'Authorization: Bearer ya29.t' && $calls[0]['data']['link'] === '/messages/abc');
    check('delivered row marked SENT, dead token removed', $s['sent'] === 1 && $s['dropped_tokens'] === 1 && $count("status = 'SENT'") === 1
        && (int)$pdo->query("SELECT COUNT(*) FROM device_push_tokens WHERE token = 'tok-a2'")->fetchColumn() === 0);

    $calls = [];
    $s = push_process_batch($pdo, 'ustanomi-test', $access, $http, $now);
    check('nothing due: no FCM call, no token fetched', $calls === [] && $tokenFetches === 1);

    // A temporary failure is retried later, then given up after the attempts.
    notify_user($pdo, 1, 'SYSTEM', 'Bilgi', 'x', '/profile');
    $script = [['status' => 503, 'body' => $fcmErr(503, 'UNAVAILABLE')]];
    $s = push_process_batch($pdo, 'ustanomi-test', $access, $http, $now);
    $row = $pdo->query("SELECT * FROM push_outbox ORDER BY id DESC LIMIT 1")->fetch();
    check('503: stays PENDING with a later attempt', $s['retried'] === 1 && $row['status'] === 'PENDING' && (int)$row['attempts'] === 1
        && $row['next_attempt_at'] === gmdate('Y-m-d H:i:s', $now + 60));
    $calls = [];
    push_process_batch($pdo, 'ustanomi-test', $access, $http, $now + 30);
    check('not resent before its time', $calls === []);
    $pdo->exec("UPDATE push_outbox SET attempts = " . (PUSH_MAX_ATTEMPTS - 1) . " WHERE id = " . (int)$row['id']);
    $script = [['status' => 503, 'body' => '{}']];
    push_process_batch($pdo, 'ustanomi-test', $access, $http, $now + 3600 - 1);
    check('last attempt failing marks it DEAD', $pdo->query('SELECT status FROM push_outbox WHERE id = ' . (int)$row['id'])->fetchColumn() === 'DEAD');

    // Our credentials refused: the run stops, the row is untouched.
    notify_user($pdo, 1, 'SYSTEM', 'Bilgi 2', 'x', '/profile');
    $id = (int)$pdo->query('SELECT MAX(id) FROM push_outbox')->fetchColumn();
    $script = [['status' => 401, 'body' => '{}']];
    $s = push_process_batch($pdo, 'ustanomi-test', $access, $http, $now);
    $row = $pdo->query("SELECT status, attempts FROM push_outbox WHERE id = $id")->fetch();
    check('401 stops the run and keeps the row as it was', $s['stopped'] && $row['status'] === 'PENDING' && (int)$row['attempts'] === 0);

    // Too old to be news.
    $s = push_process_batch($pdo, 'ustanomi-test', $access, $http, $now + PUSH_MAX_AGE_S + 120);
    check('a push older than an hour expires unsent', $s['expired'] >= 1
        && $pdo->query("SELECT last_error FROM push_outbox WHERE id = $id")->fetchColumn() === 'expired');

    // A deactivated account is never pushed; the last device gone = DEAD, no call.
    $pdo->exec("INSERT INTO user_notifications (id, user_id, notif_type, title, body, deep_link) VALUES (900, 4, 'SYSTEM', 't', 'b', '')");
    push_enqueue($pdo, 900, 4, gmdate('Y-m-d H:i:s', $now));
    $calls = [];
    push_process_batch($pdo, 'ustanomi-test', $access, $http, $now);
    check('inactive account: no FCM call', $calls === []);
    notify_user($pdo, 1, 'SYSTEM', 'Bilgi 3', 'x', '/profile');
    $pdo->exec("DELETE FROM device_push_tokens WHERE user_id = 1");
    $calls = [];
    push_process_batch($pdo, 'ustanomi-test', $access, $http, $now);
    check('device removed before sending: DEAD "no device", no call', $calls === []
        && $pdo->query('SELECT last_error FROM push_outbox ORDER BY id DESC LIMIT 1')->fetchColumn() === 'no device');

    check('prune removes finished rows older than a week only', push_prune($pdo, $now + 8 * 86400) >= 3 && $count("status = 'PENDING'") >= 1);
} else {
    echo "SKIPPED: pdo_sqlite not loaded (queue and worker)\n";
}

// --- Wiring ---
$worker = (string)file_get_contents(__DIR__ . '/../../scripts/push-worker.php');
check('worker is CLI only and single-instance', str_contains($worker, "PHP_SAPI !== 'cli'") && str_contains($worker, 'LOCK_EX | LOCK_NB'));
check('worker never prints the service account', !str_contains($worker, 'private_key'));
$schema = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
check('schema has push_outbox with cascades', str_contains($schema, 'CREATE TABLE IF NOT EXISTS push_outbox')
    && str_contains($schema, 'REFERENCES user_notifications(id) ON DELETE CASCADE'));

echo $failures === 0 ? "\nALL PASS\n" : "\n$failures FAILURE(S)\n";
exit($failures === 0 ? 0 : 1);
