<?php
declare(strict_types=1);

require_once __DIR__ . '/runtime-environment.php';

/**
 * Push delivery through Firebase Cloud Messaging (HTTP v1).
 *
 * notify_user() queues a row in push_outbox; scripts/push-worker.php calls
 * push_process_batch() every minute. The FCM service account JSON lives
 * outside the web root; its path comes from USTANOMI_FCM_SERVICE_ACCOUNT in
 * the env file. Without it the worker does nothing and the queue waits.
 *
 * The HTTP transport is a callable so tests run without the network:
 *   fn(string $method, string $url, array $headers, string $body): array{status:int, body:string}
 */

const PUSH_MAX_ATTEMPTS = 5;
/** A push older than this is no longer news: it is dropped, the in-app row stays. */
const PUSH_MAX_AGE_S = 3600;
const PUSH_BATCH_SIZE = 100;
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

/**
 * Reads and checks the service account file.
 *
 * @return array{project_id:string, client_email:string, private_key:string, token_uri:string}|null
 */
function fcm_service_account(?string $path = null): ?array
{
    if (local_environment()) {
        return null;
    }
    $path ??= trim((string)(getenv('USTANOMI_FCM_SERVICE_ACCOUNT') ?: ''));
    if ($path === '' || !is_file($path) || !is_readable($path)) {
        return null;
    }
    $j = json_decode((string)file_get_contents($path), true);
    if (!is_array($j)) {
        return null;
    }
    foreach (['project_id', 'client_email', 'private_key'] as $k) {
        if (!is_string($j[$k] ?? null) || $j[$k] === '') {
            return null;
        }
    }
    $tokenUri = is_string($j['token_uri'] ?? null) && $j['token_uri'] !== '' ? $j['token_uri'] : 'https://oauth2.googleapis.com/token';
    return [
        'project_id'   => $j['project_id'],
        'client_email' => $j['client_email'],
        'private_key'  => $j['private_key'],
        'token_uri'    => $tokenUri,
    ];
}

function push_base64url(string $raw): string
{
    return rtrim(strtr(base64_encode($raw), '+/', '-_'), '=');
}

/**
 * Signed JWT (RS256) that Google trades for an access token.
 *
 * @param array{client_email:string, private_key:string, token_uri:string} $sa
 */
function fcm_jwt_assertion(array $sa, int $now): string
{
    $header = push_base64url((string)json_encode(['alg' => 'RS256', 'typ' => 'JWT']));
    $claims = push_base64url((string)json_encode([
        'iss'   => $sa['client_email'],
        'scope' => FCM_SCOPE,
        'aud'   => $sa['token_uri'],
        'iat'   => $now,
        'exp'   => $now + 3600,
    ]));
    $key = openssl_pkey_get_private($sa['private_key']);
    if ($key === false) {
        throw new RuntimeException('FCM private key unreadable');
    }
    $sig = '';
    if (!openssl_sign($header . '.' . $claims, $sig, $key, OPENSSL_ALGO_SHA256)) {
        throw new RuntimeException('FCM JWT signing failed');
    }
    return $header . '.' . $claims . '.' . push_base64url($sig);
}

/**
 * @param array{client_email:string, private_key:string, token_uri:string} $sa
 */
function fcm_access_token(array $sa, callable $http, int $now): string
{
    $res = $http('POST', $sa['token_uri'], ['Content-Type: application/x-www-form-urlencoded'], http_build_query([
        'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        'assertion'  => fcm_jwt_assertion($sa, $now),
    ]));
    $j = json_decode($res['body'], true);
    $token = is_array($j) ? ($j['access_token'] ?? null) : null;
    if ($res['status'] !== 200 || !is_string($token) || $token === '') {
        // Never log the body: it may echo parts of the assertion.
        throw new RuntimeException('FCM token request failed: HTTP ' . $res['status']);
    }
    return $token;
}

/**
 * The FCM v1 message for one device. data carries what the app needs to open
 * the right screen; values must be strings.
 *
 * @param array{id:int|string, notif_type:string, title:string, body:string, deep_link:string} $n
 */
function fcm_message(string $token, array $n, int $badge): array
{
    $title = html_entity_decode((string)$n['title'], ENT_QUOTES | ENT_HTML5, 'UTF-8');
    $body  = html_entity_decode((string)$n['body'], ENT_QUOTES | ENT_HTML5, 'UTF-8');
    return ['message' => [
        'token'        => $token,
        'notification' => ['title' => $title, 'body' => $body],
        'data'         => [
            'notificationId' => (string)$n['id'],
            'type'           => (string)$n['notif_type'],
            'link'           => (string)$n['deep_link'],
        ],
        'android' => [
            'priority'     => 'HIGH',
            'notification' => ['channel_id' => 'ustanomi_default', 'tag' => 'n' . $n['id']],
        ],
        'apns' => [
            'payload' => ['aps' => ['sound' => 'default', 'badge' => max(0, $badge)]],
        ],
    ]];
}

/**
 * What one FCM answer means for the device token and the queue row.
 * ok: delivered · drop: token is dead, forget it · retry: try later ·
 * auth: our credentials are wrong, stop the run · fail: this message is bad.
 */
function fcm_classify(int $status, string $body): string
{
    if ($status === 200) {
        return 'ok';
    }
    $j = json_decode($body, true);
    $err = is_array($j) ? ($j['error'] ?? []) : [];
    $code = '';
    foreach ((array)($err['details'] ?? []) as $d) {
        if (is_array($d) && is_string($d['errorCode'] ?? null)) {
            $code = $d['errorCode'];
        }
    }
    if ($status === 404 || $code === 'UNREGISTERED') {
        return 'drop';
    }
    if ($status === 400 && ($code === 'INVALID_ARGUMENT' || $code === '')
        && str_contains(strtolower((string)($err['message'] ?? '')), 'registration token')) {
        return 'drop';
    }
    if ($code === 'SENDER_ID_MISMATCH') {
        return 'drop'; // a token from another Firebase project
    }
    if ($status === 401 || $status === 403 || $code === 'THIRD_PARTY_AUTH_ERROR') {
        return 'auth';
    }
    if ($status === 429 || $status >= 500 || $status === 0) {
        return 'retry';
    }
    return 'fail';
}

/** Seconds to wait before attempt n+1 (1, 2, 4, 8 … minutes). */
function push_backoff_s(int $attempts): int
{
    return 60 * (2 ** max(0, min($attempts - 1, 6)));
}

/**
 * Sends the due rows of push_outbox. Returns counts for the log.
 * $accessToken is fetched lazily, once, only when there is something to send.
 *
 * @param callable():string $accessToken
 * @return array{sent:int, retried:int, dead:int, expired:int, dropped_tokens:int, stopped:bool}
 */
function push_process_batch(PDO $pdo, string $projectId, callable $accessToken, callable $http, int $now, int $limit = PUSH_BATCH_SIZE): array
{
    $stats = ['sent' => 0, 'retried' => 0, 'dead' => 0, 'expired' => 0, 'dropped_tokens' => 0, 'stopped' => false];
    $nowS = gmdate('Y-m-d H:i:s', $now);

    $exp = $pdo->prepare("UPDATE push_outbox SET status = 'DEAD', last_error = 'expired' WHERE status = 'PENDING' AND created_at < :old");
    $exp->execute([':old' => gmdate('Y-m-d H:i:s', $now - PUSH_MAX_AGE_S)]);
    $stats['expired'] = $exp->rowCount();

    $due = $pdo->prepare(
        "SELECT o.id AS outbox_id, o.user_id, o.attempts, n.id, n.notif_type, n.title, n.body, n.deep_link
         FROM push_outbox o JOIN user_notifications n ON n.id = o.notification_id
         JOIN users u ON u.id = o.user_id AND u.is_active = 1
         WHERE o.status = 'PENDING' AND o.next_attempt_at <= :now
         ORDER BY o.id LIMIT " . max(1, $limit)
    );
    $due->execute([':now' => $nowS]);
    $rows = $due->fetchAll(PDO::FETCH_ASSOC);
    if ($rows === []) {
        return $stats;
    }

    $bearer = $accessToken();
    $url = 'https://fcm.googleapis.com/v1/projects/' . rawurlencode($projectId) . '/messages:send';
    $tokensQ = $pdo->prepare('SELECT token FROM device_push_tokens WHERE user_id = :u');
    $badgeQ  = $pdo->prepare('SELECT COUNT(*) FROM user_notifications WHERE user_id = :u AND is_read = 0');
    $dropQ   = $pdo->prepare('DELETE FROM device_push_tokens WHERE token = :t');
    $sentQ   = $pdo->prepare("UPDATE push_outbox SET status = 'SENT', sent_at = :now, attempts = attempts + 1, last_error = NULL WHERE id = :id");
    $retryQ  = $pdo->prepare('UPDATE push_outbox SET attempts = attempts + 1, next_attempt_at = :next, last_error = :e WHERE id = :id');
    $deadQ   = $pdo->prepare("UPDATE push_outbox SET status = 'DEAD', attempts = attempts + 1, last_error = :e WHERE id = :id");

    foreach ($rows as $r) {
        $uid = (int)$r['user_id'];
        $tokensQ->execute([':u' => $uid]);
        $tokens = $tokensQ->fetchAll(PDO::FETCH_COLUMN);
        $badgeQ->execute([':u' => $uid]);
        $badge = (int)$badgeQ->fetchColumn();

        $ok = 0;
        $retry = 0;
        $lastErr = '';
        foreach ($tokens as $token) {
            $res = $http('POST', $url, ['Authorization: Bearer ' . $bearer, 'Content-Type: application/json'],
                (string)json_encode(fcm_message((string)$token, $r, $badge), JSON_UNESCAPED_UNICODE));
            $kind = fcm_classify($res['status'], $res['body']);
            if ($kind === 'auth') {
                // Our credentials: no device is at fault, the row waits untouched.
                $stats['stopped'] = true;
                error_log('push worker: FCM refused our credentials (HTTP ' . $res['status'] . ')');
                return $stats;
            }
            if ($kind === 'ok') {
                $ok++;
            } elseif ($kind === 'drop') {
                $dropQ->execute([':t' => $token]);
                $stats['dropped_tokens']++;
            } elseif ($kind === 'retry') {
                $retry++;
                $lastErr = 'HTTP ' . $res['status'];
            } else {
                $lastErr = 'HTTP ' . $res['status'];
            }
        }

        $attempts = (int)$r['attempts'] + 1;
        if ($ok > 0) {
            // Delivered to at least one device; a retry would duplicate it there.
            $sentQ->execute([':now' => $nowS, ':id' => $r['outbox_id']]);
            $stats['sent']++;
        } elseif ($retry > 0 && $attempts < PUSH_MAX_ATTEMPTS) {
            $retryQ->execute([':next' => gmdate('Y-m-d H:i:s', $now + push_backoff_s($attempts)), ':e' => $lastErr, ':id' => $r['outbox_id']]);
            $stats['retried']++;
        } else {
            // Out of attempts, a rejected message, or no live device left.
            $deadQ->execute([':e' => $lastErr !== '' ? $lastErr : 'no device', ':id' => $r['outbox_id']]);
            $stats['dead']++;
        }
    }
    return $stats;
}

/** Real transport: curl with short timeouts. */
function push_curl_http(string $method, string $url, array $headers, string $body): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST  => $method,
        CURLOPT_HTTPHEADER     => $headers,
        CURLOPT_POSTFIELDS     => $body,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CONNECTTIMEOUT => 5,
        CURLOPT_TIMEOUT        => 15,
    ]);
    $out = curl_exec($ch);
    $status = $out === false ? 0 : (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return ['status' => $status, 'body' => is_string($out) ? $out : ''];
}

/** Queue housekeeping: delivered/dead rows are kept a week for support, then removed. */
function push_prune(PDO $pdo, int $now, int $keepDays = 7): int
{
    $q = $pdo->prepare("DELETE FROM push_outbox WHERE status <> 'PENDING' AND created_at < :old");
    $q->execute([':old' => gmdate('Y-m-d H:i:s', $now - $keepDays * 86400)]);
    return $q->rowCount();
}
