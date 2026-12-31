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
 *   POST /api/me.php {action:become_pro, fullName, tckn, professionTitle, city,
 *                     handle, documentIds[], escrowConsent:true}
 *                                            -> 200 {user} role MASTER, kycStatus PENDING_REVIEW
 *                                               (400 validation, 409 handle/TCKN taken)
 *   GET returns kycStatus (NONE/PENDING_REVIEW/APPROVED/REJECTED) + rejectionReason.
 */

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/profile.php';
require_once __DIR__ . '/../includes/kyc.php';
init_secure_session();

/** Same transaction for creation, KYC and later edits. */
function save_service_areas(PDO $pdo, int $id, array $values): void
{
    $pdo->prepare("UPDATE pro_social_profiles SET
        service_districts = COALESCE(?, service_districts),
        workshop_address = NULLIF(COALESCE(?, workshop_address), ''),
        work_mode = COALESCE(?, work_mode)
        WHERE user_id = ?")->execute([
            $values['serviceDistricts'] ?? null, $values['workshopAddress'] ?? null,
            $values['workMode'] ?? null, $id,
        ]);
}

/** users row + phone/pro profile/kyc columns -> the `user` object. */
function me_load_user(PDO $pdo, array $user): array
{
    // An account without a handle gets one here (includes/social.php).
    user_handle_ensure($pdo, (int)$user['id']);
    $q = $pdo->prepare(
        'SELECT u.phone, u.terms_version, u.role, u.is_verified_master, u.bio, u.avatar_path,
                COALESCE(sp.handle, u.handle) AS handle, sp.profession_title, COALESCE(sp.city, u.city) AS city, sp.district, sp.service_districts, (CHAR_LENGTH(sp.workshop_address) >= 8) AS has_workshop_address, sp.work_mode, sp.warranty_months, k.kyc_status, k.rejection_reason,
                (SELECT COUNT(*) FROM pro_follows f WHERE f.target_user_id = u.id) AS followers_count,
                (SELECT COUNT(*) FROM pro_follows f WHERE f.follower_user_id = u.id) AS following_count,
                (SELECT COALESCE(SUM(t.likes_count), 0) FROM talent_posts t
                  WHERE t.author_user_id = u.id AND t.moderation_state = "VISIBLE") AS likes_count,
                (SELECT COUNT(*) FROM talent_posts t
                  WHERE t.author_user_id = u.id AND t.moderation_state = "VISIBLE") AS posts_count
         FROM users u
         LEFT JOIN pro_social_profiles sp ON sp.user_id = u.id
         LEFT JOIN user_kyc_identities k ON k.user_id = u.id
         WHERE u.id = :id'
    );
    $q->execute([':id' => $user['id']]);
    $row = $q->fetch() ?: [];
    // Role/badge may have changed in this request (become_pro); trust the row.
    if (isset($row['role'])) {
        $user['role'] = $row['role'];
        $user['is_verified_master'] = $row['is_verified_master'];
    }
    return me_user_payload($user, $row);
}

$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

if ($method === 'POST') {
    $payload = read_json_body();
    require_valid_csrf($payload);
    if ((string)($payload['action'] ?? '') === 'logout') {
        // This device's refresh token dies too (other devices stay signed in).
        require_once __DIR__ . '/../includes/auth-sessions.php';
        auth_session_revoke_token(db(), (string)($payload['refreshToken'] ?? ''), 'LOGOUT');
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
            if (array_key_exists('bio', $values)) {
                $pdo->prepare('UPDATE users SET bio = :bio WHERE id = :id')
                    ->execute([':bio' => $values['bio'], ':id' => $user['id']]);
            }

            if (isset($values['handle']) && user_handle_taken($pdo, $values['handle'], (int)$user['id'])) {
                $pdo->rollBack();
                json_response(['status' => 'error', 'message' => 'Bu kullanıcı adı alınmış.', 'errors' => ['handle' => 'Bu kullanıcı adı alınmış.']], 409);
            }
            if ((string)$user['role'] !== 'MASTER') {
                // No pro profile: handle and city live on the account itself.
                if (isset($values['handle'])) {
                    user_handle_sync($pdo, (int)$user['id'], $values['handle']);
                }
                if (isset($values['city'])) {
                    $pdo->prepare('UPDATE users SET city = :c WHERE id = :id')->execute([':c' => $values['city'], ':id' => $user['id']]);
                }
            }
            if ((string)$user['role'] === 'MASTER') {
                $has = $pdo->prepare('SELECT handle FROM pro_social_profiles WHERE user_id = :id LIMIT 1');
                $has->execute([':id' => $user['id']]);
                $existingHandle = $has->fetchColumn();
                if ($existingHandle === false) {
                    // First edit creates the public profile; both handle and profession are required then.
                    $handle = $values['handle'] ?? null;
                    if ($handle === null) {
                        $pdo->rollBack();
                        json_response(['status' => 'error', 'message' => 'Bir kullanıcı adı seçin.', 'errors' => ['handle' => 'Bir kullanıcı adı seçin.']], 400);
                    }
                    $professionTitle = $values['professionTitle'] ?? null;
                    if ($professionTitle === null || $professionTitle === '') {
                        $pdo->rollBack();
                        json_response(['status' => 'error', 'message' => 'Bir meslek seçin.', 'errors' => ['professionTitle' => 'Bir meslek seçin.']], 400);
                    }
                    $pdo->prepare(
                        'INSERT INTO pro_social_profiles (user_id, handle, profession_title, city, district)
                         VALUES (:id, :h, :t, :c, :d)'
                    )->execute([
                        ':id' => $user['id'],
                        ':h'  => $handle,
                        ':t'  => $professionTitle,
                        ':c'  => $values['city'] ?? 'Konya',
                        ':d'  => $values['district'] ?? '',
                    ]);
                } else {
                    $sets = [];
                    if (isset($values['city'])) {
                        $pdo->prepare("UPDATE pro_social_profiles SET district='', service_districts=NULL, workshop_address=NULL
                            WHERE user_id=? AND city<>?")->execute([$user['id'], $values['city']]);
                    }
                    $params = [':id' => $user['id']];
                    foreach (['handle' => 'handle', 'professionTitle' => 'profession_title', 'city' => 'city', 'district' => 'district', 'warrantyMonths' => 'warranty_months'] as $key => $col) {
                        if (isset($values[$key])) {
                            $sets[] = "$col = :$key";
                            $params[":$key"] = $values[$key];
                        }
                    }
                    if ($sets !== []) {
                        $pdo->prepare('UPDATE pro_social_profiles SET ' . implode(', ', $sets) . ' WHERE user_id = :id')->execute($params);
                    }
                }
                save_service_areas($pdo, (int)$user['id'], $values);
                $areaCheck = $pdo->prepare('SELECT work_mode, workshop_address FROM pro_social_profiles WHERE user_id = ? LIMIT 1');
                $areaCheck->execute([$user['id']]);
                $areaState = $areaCheck->fetch() ?: [];
                if (($areaState['work_mode'] ?? 'ONSITE') === 'WORKSHOP'
                    && mb_strlen(trim((string)($areaState['workshop_address'] ?? ''))) < 8) {
                    $pdo->rollBack();
                    $msg = 'Atölye çalışması için en az 8 karakterlik atölye adresi girin.';
                    json_response(['status' => 'error', 'message' => $msg, 'errors' => ['workshopAddress' => $msg]], 400);
                }
                // The account row carries the same handle and city.
                user_handle_sync($pdo, (int)$user['id'], (string)($values['handle'] ?? $existingHandle), $values['city'] ?? null);
            }
            $pdo->commit();
        } catch (Throwable $ex) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            log_security_audit('PROFILE_UPDATE_FAILED', 'USER', (string)$user['id'], ['exception_type' => get_debug_type($ex)]);
            json_response(['status' => 'error', 'message' => 'Profil güncellenemedi.'], 500);
        }
        log_security_audit('PROFILE_UPDATED', 'USER', (string)$user['id'], ['fields' => array_keys($values)]);
        $user['full_name'] = $values['fullName'];
        json_response(['status' => 'ok', 'user' => me_load_user($pdo, $user)]);
    }
    if ((string)($payload['action'] ?? '') === 'become_pro') {
        enforce_waf_rate_limit('become_pro', 5, 3600);
        $user = require_authenticated_user(['CUSTOMER', 'MASTER']);
        $pdo = db();
        $kyc = $pdo->prepare('SELECT id, kyc_status FROM user_kyc_identities WHERE user_id = :id LIMIT 1');
        $kyc->execute([':id' => $user['id']]);
        $existingKyc = $kyc->fetch() ?: null;
        if (!can_apply_for_pro($user, $existingKyc['kyc_status'] ?? null)) {
            json_response(['status' => 'error', 'errorCode' => 'KYC_ALREADY_SUBMITTED', 'message' => 'Uzman başvurunuz zaten kayıtlı.'], 409);
        }
        $v = validate_become_pro($payload);
        if ($v['errors'] !== []) {
            json_response(['status' => 'error', 'message' => reset($v['errors']), 'errors' => $v['errors']], 400);
        }
        $values = $v['values'];

        $in = implode(',', array_fill(0, count($values['documentIds']), '?'));
        $docs = $pdo->prepare("SELECT id, uploader_user_id, doc_category FROM uploaded_documents WHERE id IN ($in)");
        $docs->execute($values['documentIds']);
        $docRows = $docs->fetchAll();
        $docErr = kyc_documents_error($values['documentIds'], $docRows, (int)$user['id']);
        if ($docErr !== null) {
            json_response(['status' => 'error', 'message' => $docErr, 'errors' => ['documentIds' => $docErr]], 400);
        }
        [$idCardDocId, $certDocId] = kyc_document_slots($docRows);
        load_env_file();
        try {
            $idKey = identity_hash_key();
        } catch (RuntimeException $ex) {
            log_security_audit('IDENTITY_HASH_KEY_MISSING', 'USER', (string)$user['id'], ['exception_type' => get_debug_type($ex)]);
            json_response([
                'status'    => 'error',
                'errorCode' => 'IDENTITY_HASH_KEY_MISSING',
                'message'   => 'Kimlik doğrulama şu an kaydedilemiyor; lütfen daha sonra tekrar deneyin.',
            ], 503);
        }
        $tcknHash = tckn_hash($values['tckn'], $idKey);
        $legacyTcknHash = identity_legacy_hash($values['tckn']);

        $pdo->beginTransaction();
        try {
            // Recheck eligibility under a per-account lock. Two signed-in devices
            // may have read the same rejected or absent application above.
            $owner = $pdo->prepare('SELECT role, is_verified_master, is_suspended FROM users WHERE id = ? FOR UPDATE');
            $owner->execute([(int)$user['id']]);
            $locked = $owner->fetch();
            $review = $pdo->prepare('SELECT id, kyc_status FROM user_kyc_identities WHERE user_id = ? FOR UPDATE');
            $review->execute([(int)$user['id']]);
            $existingKyc = $review->fetch() ?: null;
            if (!$locked || (int)$locked['is_suspended'] || (int)$locked['is_verified_master']
                || !can_apply_for_pro($locked, $existingKyc['kyc_status'] ?? null)
                || ($existingKyc && !in_array($existingKyc['kyc_status'], ['REJECTED', 'NONE'], true))) {
                $pdo->rollBack();
                json_response(['status'=>'error', 'errorCode'=>'KYC_ALREADY_SUBMITTED', 'message'=>'Başvuru durumunu kontrol et.'], 409);
            }
            $dup = $pdo->prepare('SELECT user_id FROM user_kyc_identities WHERE tckn_sha256 IN (:h, :h1) AND user_id <> :id LIMIT 1');
            $dup->execute([':h' => $tcknHash, ':h1' => $legacyTcknHash, ':id' => $user['id']]);
            if ($dup->fetchColumn()) {
                $pdo->rollBack();
                log_security_audit('KYC_DUPLICATE_TCKN_REJECTED', 'USER', (string)$user['id']);
                json_response(['status' => 'error', 'errorCode' => 'TCKN_TAKEN', 'message' => 'Bu T.C. Kimlik Numarası ile kayıtlı bir uzman hesabı var.', 'errors' => ['tckn' => 'Bu T.C. Kimlik Numarası kullanımda.']], 409);
            }
            if (user_handle_taken($pdo, $values['handle'], (int)$user['id'])) {
                $pdo->rollBack();
                json_response(['status' => 'error', 'errorCode' => 'HANDLE_TAKEN', 'message' => 'Bu kullanıcı adı alınmış.', 'errors' => ['handle' => 'Bu kullanıcı adı alınmış.']], 409);
            }

            $pdo->prepare("UPDATE users SET full_name = :name, role = 'MASTER', is_verified_master = 0 WHERE id = :id")
                ->execute([':name' => $values['fullName'], ':id' => $user['id']]);

            if ($existingKyc === null) {
                $pdo->prepare(
                    'INSERT INTO user_kyc_identities (user_id, tckn_sha256, tckn_hash_v, tckn_masked, kvkk_consent_at, escrow_contract_consent_at,
                        kyc_status, document_id, certificate_document_id, rejection_reason, reviewed_by_admin_id, reviewed_at, created_at)
                     VALUES (:id, :h, 2, :m, NOW(), NOW(), "PENDING_REVIEW", :doc, :cert, NULL, NULL, NULL, NOW())'
                )->execute([':id' => $user['id'], ':h' => $tcknHash, ':m' => tckn_masked($values['tckn']), ':doc' => $idCardDocId, ':cert' => $certDocId]);
            } else {
                // Re-application after a rejection: same row, fresh review.
                $pdo->prepare(
                    'UPDATE user_kyc_identities SET tckn_sha256 = :h, tckn_hash_v = 2, tckn_masked = :m, kvkk_consent_at = NOW(),
                        escrow_contract_consent_at = NOW(), kyc_status = "PENDING_REVIEW", document_id = :doc,
                        certificate_document_id = :cert, rejection_reason = NULL, reviewed_by_admin_id = NULL, reviewed_at = NULL
                     WHERE id = :kid'
                )->execute([':h' => $tcknHash, ':m' => tckn_masked($values['tckn']), ':doc' => $idCardDocId, ':cert' => $certDocId, ':kid' => $existingKyc['id']]);
            }

            $has = $pdo->prepare('SELECT handle FROM pro_social_profiles WHERE user_id = :id LIMIT 1');
            $has->execute([':id' => $user['id']]);
            $existingHandle = $has->fetchColumn();
            if ($existingHandle === false) {
                $pdo->prepare(
                    'INSERT INTO pro_social_profiles (user_id, handle, profession_title, city, district) VALUES (:id, :h, :t, :c, :d)'
                )->execute([':id' => $user['id'], ':h' => $values['handle'], ':t' => $values['professionTitle'], ':c' => $values['city'], ':d' => $values['district'] ?? '']);
            } else {
                $pdo->prepare('UPDATE pro_social_profiles SET handle = :h, profession_title = :t, city = :c, district = :d WHERE user_id = :id')
                    ->execute([':id' => $user['id'], ':h' => $values['handle'], ':t' => $values['professionTitle'], ':c' => $values['city'], ':d' => $values['district'] ?? '']);
            }
            save_service_areas($pdo, (int)$user['id'], $values + ['serviceDistricts'=>'[]', 'workshopAddress'=>'']);
            user_handle_sync($pdo, (int)$user['id'], $values['handle'], $values['city']);
            $pdo->commit();
        } catch (Throwable $ex) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            log_security_audit('BECOME_PRO_FAILED', 'USER', (string)$user['id'], ['exception_type' => get_debug_type($ex)]);
            json_response(['status' => 'error', 'message' => 'Başvuru kaydedilemedi.'], 500);
        }
        $_SESSION['user_role'] = 'MASTER';
        log_security_audit('BECOME_PRO_SUBMITTED', 'USER', (string)$user['id'], ['tckn_masked' => tckn_masked($values['tckn']), 'documents' => count($docRows)]);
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
