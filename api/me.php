<?php
declare(strict_types=1);

/**
 * Current session.
 *   GET  /api/me.php                         -> 200 {user} or 401 when not signed in
 *   POST /api/me.php {action:logout}         -> ends the session
 *   POST /api/me.php {action:update_profile, fullName, city, handle?, professionTitle?}
 *                                            -> 200 {user} (handle/title only for MASTER)
 *   POST /api/me.php {action:accept_terms, termsVersion}
 *                                            -> 200 {user} with needsConsent=false
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/profile.php';
init_secure_session();

/** users row + phone/pro profile columns -> the `user` object. */
function me_load_user(PDO $pdo, array $user): array
{
    $q = $pdo->prepare(
        'SELECT u.phone, u.terms_version, sp.handle, sp.profession_title, sp.city
         FROM users u LEFT JOIN pro_social_profiles sp ON sp.user_id = u.id WHERE u.id = :id'
    );
    $q->execute([':id' => $user['id']]);
    return me_user_payload($user, $q->fetch() ?: []);
}

$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

if ($method === 'POST') {
    $payload = read_json_body();
    require_valid_csrf($payload);
    if ((string)($payload['action'] ?? '') === 'logout') {
        $_SESSION = [];
        if (ini_get('session.use_cookies')) {
            $p = session_get_cookie_params();
            setcookie(session_name(), '', time() - 42000, $p['path'], $p['domain'], (bool)$p['secure'], (bool)$p['httponly']);
        }
        session_destroy();
        json_response(['status' => 'ok']);
    }
    if ((string)($payload['action'] ?? '') === 'accept_terms') {
        // Re-consent after a legal texts update (me.php GET said needsConsent).
        enforce_waf_rate_limit('accept_terms', 20, 3600);
        $user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
        $v = validate_signup_consent(['ageConfirmed' => true, 'termsVersion' => $payload['termsVersion'] ?? null]);
        if ($v['errors'] !== []) {
            json_response(consent_error_payload($v['errors']), 400);
        }
        $pdo = db();
        record_user_consent($pdo, (int)$user['id'], consent_client_ip($_SERVER));
        log_security_audit('CONSENT_RECORDED', 'USER', (string)$user['id'], ['version' => USTANOMI_TERMS_VERSION, 'via' => 'accept_terms']);
        json_response(['status' => 'ok', 'user' => me_load_user($pdo, $user)]);
    }
    if ((string)($payload['action'] ?? '') === 'update_profile') {
        enforce_waf_rate_limit('update_profile', 20, 3600);
        $user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
        $v = validate_profile_update($payload, (string)$user['role']);
        if ($v['errors'] !== []) {
            json_response(['status' => 'error', 'message' => reset($v['errors']), 'errors' => $v['errors']], 400);
        }
        $values = $v['values'];
        $pdo = db();
        $pdo->beginTransaction();
        try {
            $pdo->prepare('UPDATE users SET full_name = :name WHERE id = :id')
                ->execute([':name' => $values['fullName'], ':id' => $user['id']]);

            if ((string)$user['role'] === 'MASTER') {
                if (isset($values['handle'])) {
                    $taken = $pdo->prepare('SELECT user_id FROM pro_social_profiles WHERE handle = :h AND user_id <> :id LIMIT 1');
                    $taken->execute([':h' => $values['handle'], ':id' => $user['id']]);
                    if ($taken->fetchColumn()) {
                        $pdo->rollBack();
                        json_response(['status' => 'error', 'message' => 'Bu kullanıcı adı alınmış.', 'errors' => ['handle' => 'Bu kullanıcı adı alınmış.']], 409);
                    }
                }
                $has = $pdo->prepare('SELECT handle FROM pro_social_profiles WHERE user_id = :id LIMIT 1');
                $has->execute([':id' => $user['id']]);
                $existingHandle = $has->fetchColumn();
                if ($existingHandle === false) {
                    // First edit creates the public profile; a handle is required then.
                    $handle = $values['handle'] ?? null;
                    if ($handle === null) {
                        $pdo->rollBack();
                        json_response(['status' => 'error', 'message' => 'Bir kullanıcı adı seçin.', 'errors' => ['handle' => 'Bir kullanıcı adı seçin.']], 400);
                    }
                    $pdo->prepare(
                        'INSERT INTO pro_social_profiles (user_id, handle, profession_title, city)
                         VALUES (:id, :h, :t, :c)'
                    )->execute([
                        ':id' => $user['id'],
                        ':h'  => $handle,
                        ':t'  => $values['professionTitle'] ?? 'Usta',
                        ':c'  => $values['city'] ?? 'İstanbul',
                    ]);
                } else {
                    $sets = [];
                    $params = [':id' => $user['id']];
                    foreach (['handle' => 'handle', 'professionTitle' => 'profession_title', 'city' => 'city'] as $key => $col) {
                        if (isset($values[$key])) {
                            $sets[] = "$col = :$key";
                            $params[":$key"] = $values[$key];
                        }
                    }
                    if ($sets !== []) {
                        $pdo->prepare('UPDATE pro_social_profiles SET ' . implode(', ', $sets) . ' WHERE user_id = :id')->execute($params);
                    }
                    if (isset($values['handle']) && $values['handle'] !== $existingHandle) {
                        $pdo->prepare('UPDATE talent_posts SET pro_handle = :h WHERE pro_user_id = :id')
                            ->execute([':h' => $values['handle'], ':id' => $user['id']]);
                    }
                }
            }
            $pdo->commit();
        } catch (Throwable $ex) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            log_security_audit('PROFILE_UPDATE_FAILED', 'USER', (string)$user['id'], ['reason' => $ex->getMessage()]);
            json_response(['status' => 'error', 'message' => 'Profil güncellenemedi.'], 500);
        }
        log_security_audit('PROFILE_UPDATED', 'USER', (string)$user['id'], ['fields' => array_keys($values)]);
        $user['full_name'] = $values['fullName'];
        json_response(['status' => 'ok', 'user' => me_load_user($pdo, $user)]);
    }
    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

if ($method !== 'GET') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
json_response(['status' => 'ok', 'user' => me_load_user(db(), $user)]);
