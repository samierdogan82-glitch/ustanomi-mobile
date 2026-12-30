<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/auth-sessions.php';
require_once __DIR__ . '/../../includes/account-deletion.php';
require_once __DIR__ . '/../../includes/otp-login.php';
require_once __DIR__ . '/../../includes/service-areas.php';

admin_endpoint_headers();
$method  = admin_method();
$payload = $method === 'POST' ? read_json_body() : [];
$action  = admin_action($payload);
$pdo     = db();

function admin_load_user(PDO $pdo, int $userId): array {
    $stmt = $pdo->prepare(
        'SELECT id, email, phone, phone_otp_verified, full_name, role, is_verified_master, is_active, is_suspended, suspended_reason,
                efatura_badge, deletion_requested_at, created_at
         FROM users WHERE id = :id LIMIT 1'
    );
    $stmt->execute([':id' => $userId]);
    $row = $stmt->fetch();
    if (!$row) {
        json_response(['success' => false, 'error' => 'USER_NOT_FOUND'], 404);
    }
    return $row;
}

function admin_public_user(array $row): array {
    return [
        'id'                    => (int)$row['id'],
        'email'                 => admin_mask_email((string)$row['email']),
        'phone'                 => admin_mask_phone((string)$row['phone']),
        'has_phone'             => (string)($row['phone'] ?? '') !== '' && !str_starts_with((string)($row['phone'] ?? ''), 'del_'),
        'phone_otp_verified'    => (int)($row['phone_otp_verified'] ?? 0) === 1,
        'full_name'             => (string)$row['full_name'],
        'role'                  => (string)$row['role'],
        'verified_badge'        => (int)$row['is_verified_master'] === 1,
        'efatura_badge'         => (int)$row['efatura_badge'] === 1,
        'is_active'             => (int)$row['is_active'] === 1,
        'is_suspended'          => (int)$row['is_suspended'] === 1,
        'suspended_reason'      => $row['suspended_reason'],
        'deletion_requested_at' => $row['deletion_requested_at'],
        'created_at'            => (string)$row['created_at'],
        // Only the list query selects these; other callers get 0.
        'followers_count'       => (int)($row['followers_count'] ?? 0),
        'posts_count'           => (int)($row['posts_count'] ?? 0),
    ];
}

if ($method === 'GET') {
    if ($action === 'list') {
        require_admin_permission('users.view');
        $p = admin_pagination();
        $q = trim((string)($_GET['q'] ?? ''));
        $role = (string)($_GET['role'] ?? '');
        $status = (string)($_GET['status'] ?? '');
        $where = ['1=1'];
        $params = [];
        if ($q !== '') {
            $where[] = '(full_name LIKE :q1 OR email LIKE :q2)';
            $params[':q1'] = '%' . $q . '%';
            $params[':q2'] = '%' . $q . '%';
        }
        if (in_array($role, ['CUSTOMER', 'MASTER', 'ADMIN'], true)) {
            $where[] = 'role = :role';
            $params[':role'] = $role;
        }
        if ($status === 'suspended') {
            $where[] = 'is_suspended = 1';
        } elseif ($status === 'active') {
            $where[] = 'is_suspended = 0 AND is_active = 1';
        } elseif ($status === 'phone_review') {
            $where[] = "phone LIKE '+905%' AND (phone_otp_verified = 0 OR is_active = 0)";
        }
        // Reach of each account for moderation decisions: followers (pros only
        // have a social profile) and visible posts.
        $sql = 'SELECT id, email, phone, phone_otp_verified, full_name, role, is_verified_master, is_active, is_suspended, suspended_reason,
                       efatura_badge, deletion_requested_at, created_at,
                       COALESCE((SELECT sp.followers_count FROM pro_social_profiles sp WHERE sp.user_id = users.id), 0) AS followers_count,
                       (SELECT COUNT(*) FROM talent_posts tp WHERE tp.author_user_id = users.id AND tp.moderation_state = "VISIBLE") AS posts_count
                FROM users WHERE ' . implode(' AND ', $where) . '
                ORDER BY id DESC LIMIT :lim OFFSET :off';
        $stmt = $pdo->prepare($sql);
        foreach ($params as $k => $v) {
            $stmt->bindValue($k, $v);
        }
        $stmt->bindValue(':lim', $p['limit'], PDO::PARAM_INT);
        $stmt->bindValue(':off', $p['offset'], PDO::PARAM_INT);
        $stmt->execute();
        json_response(['success' => true, 'rows' => array_map('admin_public_user', $stmt->fetchAll())]);
    }

    if ($action === 'detail') {
        require_admin_permission('users.view');
        $userId = (int)($_GET['id'] ?? 0);
        $user = admin_public_user(admin_load_user($pdo, $userId));
        $notes = $pdo->prepare(
            'SELECT n.id, n.note, n.created_at, a.full_name AS admin_name
             FROM admin_user_notes n JOIN admin_users a ON a.id = n.admin_user_id
             WHERE n.user_id = :u ORDER BY n.id DESC LIMIT 50'
        );
        $notes->execute([':u' => $userId]);
        $jobs = $pdo->prepare(
            'SELECT request_code, title, escrow_status, agreed_amount_cents
             FROM service_requests WHERE customer_id = :u1 OR master_id = :u2 ORDER BY id DESC LIMIT 20'
        );
        $jobs->execute([':u1' => $userId, ':u2' => $userId]);
        json_response(['success' => true, 'user' => $user, 'notes' => $notes->fetchAll(), 'jobs' => $jobs->fetchAll()]);
    }

    if ($action === 'deletion_queue') {
        require_admin_permission('users.view');
        $stmt = $pdo->prepare(
            'SELECT id, email, phone, phone_otp_verified, full_name, role, is_verified_master, is_active, is_suspended, suspended_reason,
                    efatura_badge, deletion_requested_at, created_at
             FROM users WHERE deletion_requested_at IS NOT NULL AND is_active = 1 ORDER BY deletion_requested_at ASC LIMIT 200'
        );
        $stmt->execute();
        $rows = [];
        foreach ($stmt->fetchAll() as $r) {
            $pub = admin_public_user($r);
            // Same rule as the deletion itself: pool money or unpaid earnings.
            $block = account_deletion_blocker($pdo, (int)$r['id']);
            $pub['blocked_by_escrow'] = $block !== null;
            $pub['blocked_reason'] = $block['code'] ?? null;
            $rows[] = $pub;
        }
        json_response(['success' => true, 'rows' => $rows]);
    }

    if ($action === 'phone_review_queue') {
        require_admin_permission('users.view');
        $stmt = $pdo->prepare(
            "SELECT u.id, u.email, u.phone, u.phone_otp_verified, u.full_name, u.role,
                    u.is_verified_master, u.is_active, u.is_suspended, u.suspended_reason,
                    u.efatura_badge, u.deletion_requested_at, u.created_at,
                    EXISTS (
                        SELECT 1 FROM security_audit_logs a
                        WHERE a.target_type = 'USER'
                          AND a.target_id = CAST(u.id AS CHAR CHARACTER SET utf8mb4) COLLATE utf8mb4_unicode_ci
                          AND a.action IN ('OTP_USER_CREATED', 'OTP_LOGIN')
                    ) AS has_otp_audit
             FROM users u
             WHERE u.phone LIKE '+905%' AND (u.phone_otp_verified = 0 OR u.is_active = 0)
             ORDER BY u.id ASC LIMIT 200"
        );
        $stmt->execute();
        $rows = [];
        foreach ($stmt->fetchAll() as $r) {
            $pub = admin_public_user($r);
            $pub['is_phone_placeholder'] = str_ends_with(strtolower((string)$r['email']), '@' . USTANOMI_PHONE_EMAIL_DOMAIN);
            $pub['has_otp_audit'] = !empty($r['has_otp_audit']);
            $rows[] = $pub;
        }
        json_response(['success' => true, 'rows' => $rows]);
    }

    if ($action === 'unmatched_professions') {
        require_admin_permission('users.view');
        $stmt = $pdo->query(
            "SELECT u.id, COALESCE(sp.handle, u.handle) AS handle, sp.profession_title, COALESCE(sp.city, u.city) AS city
             FROM users u
             LEFT JOIN pro_social_profiles sp ON sp.user_id = u.id
             WHERE u.role = 'MASTER' AND u.is_active = 1 AND u.is_suspended = 0
             ORDER BY u.id ASC LIMIT 500"
        );
        $rows = [];
        foreach ($stmt->fetchAll() as $r) {
            $title = trim((string)($r['profession_title'] ?? ''));
            if (!service_profession_known($title)) {
                $rows[] = [
                    'id'               => (int)$r['id'],
                    'handle'           => (string)($r['handle'] ?? ''),
                    'profession_title' => $title,
                    'city'             => (string)($r['city'] ?? ''),
                ];
            }
        }
        json_response(['success' => true, 'rows' => $rows]);
    }

    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}

if ($method !== 'POST') {
    json_response(['success' => false, 'error' => 'METHOD_NOT_ALLOWED'], 405);
}

$userId = (int)($payload['user_id'] ?? 0);

if ($action === 'suspend' || $action === 'unsuspend') {
    $admin = require_admin_permission('users.suspend');
    require_admin_csrf($admin);
    $reason = require_admin_reason($payload);
    $before = admin_load_user($pdo, $userId);
    $flag = $action === 'suspend' ? 1 : 0;
    $stmt = $pdo->prepare('UPDATE users SET is_suspended = :f, suspended_reason = :r, suspended_at = :t WHERE id = :id');
    $stmt->execute([
        ':f'  => $flag,
        ':r'  => $flag === 1 ? $reason : null,
        ':t'  => $flag === 1 ? gmdate('Y-m-d H:i:s') : null,
        ':id' => $userId,
    ]);
    if ($flag === 1) {
        // Signed out on every device: refresh tokens cannot bring the session back.
        auth_sessions_revoke_user($pdo, $userId, 'SUSPENDED');
    }
    admin_audit($admin, $action === 'suspend' ? 'USER_SUSPENDED' : 'USER_UNSUSPENDED', 'USER', (string)$userId,
        ['is_suspended' => (int)$before['is_suspended']], ['is_suspended' => $flag], $reason);
    json_response(['success' => true]);
}

if ($action === 'badge') {
    $admin = require_admin_permission('users.badge');
    require_admin_csrf($admin);
    $badge = (string)($payload['badge'] ?? '');
    $value = !empty($payload['value']) ? 1 : 0;
    $column = match ($badge) {
        'verified' => 'is_verified_master',
        'efatura'  => 'efatura_badge',
        default    => null,
    };
    if ($column === null) {
        json_response(['success' => false, 'error' => 'INVALID_BADGE'], 422);
    }
    $before = admin_load_user($pdo, $userId);
    // Column name comes from the fixed whitelist above, never from user input.
    $stmt = $pdo->prepare('UPDATE users SET ' . $column . ' = :v WHERE id = :id');
    $stmt->execute([':v' => $value, ':id' => $userId]);
    admin_audit($admin, 'USER_BADGE_CHANGED', 'USER', (string)$userId, [$badge => (int)$before[$column]], [$badge => $value], '');
    json_response(['success' => true]);
}

if ($action === 'note') {
    $admin = require_admin_permission('users.note');
    require_admin_csrf($admin);
    $note = trim((string)($payload['note'] ?? ''));
    if (mb_strlen($note) < 2) {
        json_response(['success' => false, 'error' => 'NOTE_REQUIRED'], 422);
    }
    admin_load_user($pdo, $userId);
    $safe = redactKvkkPhp($note);
    $stmt = $pdo->prepare('INSERT INTO admin_user_notes (user_id, admin_user_id, note) VALUES (:u, :a, :n)');
    $stmt->execute([':u' => $userId, ':a' => $admin['id'], ':n' => mb_substr($safe, 0, 1000)]);
    admin_audit($admin, 'USER_NOTE_ADDED', 'USER', (string)$userId, null, ['note' => mb_substr($safe, 0, 200)], '');
    json_response(['success' => true]);
}

if ($action === 'reveal_pii') {
    $admin = require_admin_permission('pii.reveal');
    require_admin_csrf($admin);
    $reason = require_admin_reason($payload);
    $field = (string)($payload['field'] ?? '');
    if (!in_array($field, ['phone', 'email', 'tckn', 'iban'], true)) {
        json_response(['success' => false, 'error' => 'INVALID_FIELD'], 422);
    }
    $user = admin_load_user($pdo, $userId);
    if ($field === 'tckn' || $field === 'iban') {
        // By design the raw TCKN/IBAN never reaches the database (only SHA-256 + masked forms).
        $kyc = $pdo->prepare('SELECT tckn_masked, iban_masked FROM user_kyc_identities WHERE user_id = :u LIMIT 1');
        $kyc->execute([':u' => $userId]);
        $k = $kyc->fetch() ?: [];
        $value = (string)($field === 'tckn' ? ($k['tckn_masked'] ?? '') : ($k['iban_masked'] ?? ''));
        $note = 'Ham değer saklanmaz; yalnızca maskeli kayıt mevcuttur.';
    } else {
        $value = (string)$user[$field];
        $note = '';
    }
    admin_audit($admin, 'PII_REVEALED', 'USER', (string)$userId, null, ['field' => $field], $reason);
    json_response(['success' => true, 'field' => $field, 'value' => $value, 'note' => $note]);
}

// A KVKK deletion request that arrived outside the app (e-mail, letter,
// KEP): recorded with its reference so it enters the queue below.
if ($action === 'record_deletion_request') {
    $admin = require_admin_permission('users.delete');
    require_admin_csrf($admin);
    $reason = require_admin_reason($payload);
    $user = admin_load_user($pdo, $userId);
    if ((int)$user['is_active'] !== 1) {
        json_response(['success' => false, 'error' => 'USER_ALREADY_DELETED'], 409);
    }
    if ($user['deletion_requested_at'] === null) {
        $pdo->prepare('UPDATE users SET deletion_requested_at = UTC_TIMESTAMP() WHERE id = :id AND deletion_requested_at IS NULL')
            ->execute([':id' => $userId]);
    }
    admin_audit($admin, 'USER_DELETION_REQUEST_RECORDED', 'USER', (string)$userId,
        ['deletion_requested_at' => $user['deletion_requested_at']], ['requested' => true], $reason);
    json_response(['success' => true]);
}

// Executes a queued request: the same full cleanup as the user's own
// deletion (content, files, sessions), never an account nobody asked for.
if ($action === 'process_deletion') {
    $admin = require_admin_permission('users.delete');
    require_admin_csrf($admin);
    $reason = require_admin_reason($payload);
    $pdo->beginTransaction();
    try {
        $lock = $pdo->prepare('SELECT id, is_active, deletion_requested_at FROM users WHERE id = :id FOR UPDATE');
        $lock->execute([':id' => $userId]);
        $row = $lock->fetch();
        if (!$row) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'USER_NOT_FOUND'], 404);
        }
        if ((int)$row['is_active'] !== 1) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'USER_ALREADY_DELETED'], 409);
        }
        if ($row['deletion_requested_at'] === null) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'NO_DELETION_REQUEST',
                'message' => 'Bu hesap için kayıtlı bir silme talebi yok.'], 409);
        }
        $done = account_delete_now($pdo, $userId);
        admin_audit($admin, 'USER_DELETED_ANONYMIZED', 'USER', (string)$userId, null,
            ['anonymized' => true, 'tables' => $done['tables']], $reason);
        $pdo->commit();
    } catch (AccountDeletionBlocked $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        json_response(['success' => false, 'error' => $e->errorCode, 'message' => $e->getMessage()], 409);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
    account_deletion_finish($done);
    json_response(['success' => true]);
}

// Resolves a PHONE_REVIEW_REQUIRED conflict after manual verification:
//   verify_owner  -> marks the active account's +905XXXXXXXXX phone as OTP-verified
//   release_phone -> clears the unverified phone so the real OTP owner can sign in cleanly
if ($action === 'resolve_phone_review') {
    $admin = require_admin_permission('users.phone_review');
    require_admin_csrf($admin);
    $reason = require_admin_reason($payload);
    $resolution = (string)($payload['resolution'] ?? '');
    if (!in_array($resolution, ['verify_owner', 'release_phone'], true)) {
        json_response(['success' => false, 'error' => 'INVALID_RESOLUTION'], 422);
    }

    $pdo->beginTransaction();
    try {
        $lock = $pdo->prepare(
            'SELECT id, email, phone, is_active, is_suspended, phone_otp_verified
             FROM users WHERE id = :id FOR UPDATE'
        );
        $lock->execute([':id' => $userId]);
        $row = $lock->fetch();
        if (!$row) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'USER_NOT_FOUND'], 404);
        }

        if ((int)$row['is_suspended'] === 1) {
            $pdo->rollBack();
            json_response(['success' => false, 'error' => 'ACCOUNT_SUSPENDED'], 409);
        }

        if ($resolution === 'verify_owner') {
            if ((int)$row['is_active'] !== 1) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'USER_INACTIVE'], 409);
            }
            if (preg_match('/^\+905[0-9]{9}$/', (string)$row['phone']) !== 1) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'INVALID_PHONE'], 422);
            }
            if ((int)$row['phone_otp_verified'] === 1) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'ALREADY_VERIFIED'], 409);
            }
            $pdo->prepare('UPDATE users SET phone_otp_verified = 1 WHERE id = :id')
                ->execute([':id' => $userId]);
            auth_sessions_revoke_user($pdo, $userId, 'PHONE_REVIEW_VERIFIED');
            admin_audit(
                $admin,
                'USER_PHONE_REVIEW_VERIFIED',
                'USER',
                (string)$userId,
                ['phone_otp_verified' => 0],
                ['phone_otp_verified' => 1],
                $reason
            );
        } else {
            $phone = (string)$row['phone'];
            if ($phone === '' || str_starts_with($phone, 'del_')) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'NO_PHONE_TO_RELEASE'], 409);
            }
            if ((int)$row['phone_otp_verified'] === 1 && (int)$row['is_active'] === 1) {
                $pdo->rollBack();
                json_response(['success' => false, 'error' => 'PHONE_ALREADY_VERIFIED'], 409);
            }
            $block = account_deletion_blocker($pdo, $userId);
            if ($block !== null) {
                $pdo->rollBack();
                $adminMsg = match ($block['code']) {
                    'ACTIVE_ESCROW_BLOCKS_DELETION' => 'Hesapta aktif iş veya tutulan ödeme bulunduğu için telefon numarası serbest bırakılamaz.',
                    'UNPAID_EARNINGS_BLOCK_DELETION' => 'Hesapta ödenmemiş usta hak edişi bulunduğu için telefon numarası serbest bırakılamaz.',
                    default => 'Açık finansal kayıt bulunduğu için telefon numarası serbest bırakılamaz.',
                };
                json_response(['success' => false, 'error' => $block['code'], 'message' => $adminMsg], 409);
            }
            $pdo->prepare("UPDATE users SET phone = '', phone_otp_verified = 0 WHERE id = :id")
                ->execute([':id' => $userId]);
            auth_sessions_revoke_user($pdo, $userId, 'PHONE_RELEASED');
            admin_audit(
                $admin,
                'USER_PHONE_RELEASED',
                'USER',
                (string)$userId,
                [
                    'phone_masked' => admin_mask_phone($phone),
                    'phone_otp_verified' => (int)$row['phone_otp_verified'],
                ],
                ['phone' => '', 'phone_otp_verified' => 0],
                $reason
            );
        }
        $pdo->commit();
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }

    if ($resolution === 'verify_owner') {
        log_security_audit('OTP_USER_CREATED', 'USER', (string)$userId, ['repaired_by_admin' => (int)$admin['id']]);
    }
    json_response(['success' => true, 'resolution' => $resolution]);
}

json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);

function redactKvkkPhp(string $text): string {
    $t = preg_replace('/\bTR\d{2}(?:\s?\d{4}){5}\s?\d{2}\b/i', 'TR**[IBAN]**', $text) ?? $text;
    $t = preg_replace('/\b(?:\+?90|0)?5\d{2}[\s-]?\d{3}[\s-]?\d{2}[\s-]?\d{2}\b/', '+905**[TEL]**', $t) ?? $t;
    return preg_replace('/\b[1-9]\d{10}\b/', '***[TCKN]***', $t) ?? $t;
}
