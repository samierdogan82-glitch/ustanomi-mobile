<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/admin-security.php';

admin_endpoint_headers();
$method  = admin_method();
$payload = $method === 'POST' ? read_json_body() : [];
$action  = admin_action($payload);
$pdo     = db();
$roles   = ['SUPER_ADMIN', 'FINANCE', 'MODERATOR', 'SUPPORT'];

if ($method === 'GET' && $action === 'list') {
    require_admin_permission('admins.manage');
    $stmt = $pdo->prepare('SELECT id, email, full_name, role, is_active, totp_enabled, linked_user_id, last_login_at, created_at FROM admin_users ORDER BY id ASC');
    $stmt->execute();
    json_response(['success' => true, 'rows' => $stmt->fetchAll()]);
}

if ($method !== 'POST') {
    json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
}

$admin = require_admin_permission('admins.manage');
require_admin_csrf($admin);
// Every change to who may administer is explained in the audit log.
$reason = require_admin_reason($payload);

/** Active SUPER_ADMINs other than $exceptId. */
function admin_other_super_admins(PDO $pdo, int $exceptId): int
{
    $q = $pdo->prepare("SELECT COUNT(*) FROM admin_users WHERE role = 'SUPER_ADMIN' AND is_active = 1 AND id <> :id");
    $q->execute([':id' => $exceptId]);
    return (int)$q->fetchColumn();
}

if ($action === 'create') {
    $email = mb_strtolower(trim((string)($payload['email'] ?? '')));
    $name = trim((string)($payload['full_name'] ?? ''));
    $role = (string)($payload['role'] ?? '');
    $password = (string)($payload['password'] ?? '');
    $linked = isset($payload['linked_user_id']) && $payload['linked_user_id'] !== null ? (int)$payload['linked_user_id'] : null;
    if (!filter_var($email, FILTER_VALIDATE_EMAIL) || mb_strlen($name) < 3 || !in_array($role, $roles, true)) {
        json_response(['success' => false, 'error' => 'INVALID_INPUT'], 422);
    }
    if (strlen($password) < 12 || !preg_match('/[A-Z]/', $password) || !preg_match('/[a-z]/', $password) || !preg_match('/\d/', $password)) {
        json_response(['success' => false, 'error' => 'WEAK_PASSWORD', 'message' => 'En az 12 karakter, büyük/küçük harf ve rakam.'], 422);
    }
    // The app account this admin also uses (self-dealing checks rely on it).
    if ($linked !== null) {
        $u = $pdo->prepare('SELECT 1 FROM users WHERE id = :id');
        $u->execute([':id' => $linked]);
        if (!$u->fetchColumn()) {
            json_response(['success' => false, 'error' => 'LINKED_USER_NOT_FOUND'], 422);
        }
    }
    $rawSecret = random_bytes(20);
    $stmt = $pdo->prepare(
        'INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, linked_user_id, created_by_admin_id)
         VALUES (:e, :h, :n, :r, :t, 1, :l, :c)'
    );
    try {
        $stmt->execute([
            ':e' => $email, ':h' => password_hash($password, PASSWORD_DEFAULT), ':n' => $name, ':r' => $role,
            ':t' => admin_encrypt_totp_secret($rawSecret), ':l' => $linked, ':c' => $admin['id'],
        ]);
    } catch (PDOException $e) {
        if ($e->getCode() === '23000') {
            json_response(['success' => false, 'error' => 'EMAIL_ALREADY_EXISTS'], 409);
        }
        throw $e;
    }
    $newId = (int)$pdo->lastInsertId();
    admin_audit($admin, 'ADMIN_CREATED', 'ADMIN', (string)$newId, null, ['email' => $email, 'role' => $role, 'linked_user_id' => $linked], $reason);
    // The otpauth URI is returned exactly once so the new admin can scan it; it is never stored in plain text.
    $secret = admin_base32_encode($rawSecret);
    json_response([
        'success'  => true,
        'admin_id' => $newId,
        'otpauth'  => 'otpauth://totp/Ustanomi%20Admin:' . rawurlencode($email) . '?secret=' . $secret . '&issuer=Ustanomi&digits=6&period=30',
    ], 201);
}

$targetId = (int)($payload['admin_id'] ?? 0);
if ($targetId === $admin['id']) {
    json_response(['success' => false, 'error' => 'CANNOT_MODIFY_SELF'], 403);
}

if ($action === 'set_role') {
    $role = (string)($payload['role'] ?? '');
    if (!in_array($role, $roles, true)) {
        json_response(['success' => false, 'error' => 'INVALID_ROLE'], 422);
    }
    $prev = $pdo->prepare('SELECT role FROM admin_users WHERE id = :id');
    $prev->execute([':id' => $targetId]);
    $before = $prev->fetchColumn();
    if ($before === false) {
        json_response(['success' => false, 'error' => 'ADMIN_NOT_FOUND'], 404);
    }
    if ($before === 'SUPER_ADMIN' && $role !== 'SUPER_ADMIN' && admin_other_super_admins($pdo, $targetId) === 0) {
        json_response(['success' => false, 'error' => 'LAST_SUPER_ADMIN'], 409);
    }
    // role_changed_at restarts the 24 h money cooling-off.
    $upd = $pdo->prepare('UPDATE admin_users SET role = :r, role_changed_at = NOW() WHERE id = :id');
    $upd->execute([':r' => $role, ':id' => $targetId]);
    // Force re-login so the new role takes effect immediately.
    $rev = $pdo->prepare('UPDATE admin_sessions SET revoked_at = NOW() WHERE admin_user_id = :id AND revoked_at IS NULL');
    $rev->execute([':id' => $targetId]);
    admin_audit($admin, 'ADMIN_ROLE_CHANGED', 'ADMIN', (string)$targetId, ['role' => $before], ['role' => $role], $reason);
    json_response(['success' => true]);
}

if ($action === 'deactivate' || $action === 'activate') {
    $flag = $action === 'activate' ? 1 : 0;
    $cur = $pdo->prepare('SELECT role, is_active FROM admin_users WHERE id = :id');
    $cur->execute([':id' => $targetId]);
    $row = $cur->fetch();
    if (!$row) {
        json_response(['success' => false, 'error' => 'ADMIN_NOT_FOUND'], 404);
    }
    if ($flag === 0 && $row['role'] === 'SUPER_ADMIN' && admin_other_super_admins($pdo, $targetId) === 0) {
        json_response(['success' => false, 'error' => 'LAST_SUPER_ADMIN'], 409);
    }
    $upd = $pdo->prepare('UPDATE admin_users SET is_active = :f WHERE id = :id');
    $upd->execute([':f' => $flag, ':id' => $targetId]);
    if ($flag === 0) {
        $rev = $pdo->prepare('UPDATE admin_sessions SET revoked_at = NOW() WHERE admin_user_id = :id AND revoked_at IS NULL');
        $rev->execute([':id' => $targetId]);
    }
    admin_audit($admin, $flag === 1 ? 'ADMIN_ACTIVATED' : 'ADMIN_DEACTIVATED', 'ADMIN', (string)$targetId, ['is_active' => (int)$row['is_active']], ['is_active' => $flag], $reason);
    json_response(['success' => true]);
}

// Lost authenticator: a new TOTP secret, shown once; sessions end.
if ($action === 'reset_totp') {
    $exists = $pdo->prepare('SELECT email FROM admin_users WHERE id = :id');
    $exists->execute([':id' => $targetId]);
    $email = $exists->fetchColumn();
    if ($email === false) {
        json_response(['success' => false, 'error' => 'ADMIN_NOT_FOUND'], 404);
    }
    $rawSecret = random_bytes(20);
    $pdo->prepare('UPDATE admin_users SET totp_secret_enc = :t, totp_enabled = 1, last_totp_step = NULL WHERE id = :id')
        ->execute([':t' => admin_encrypt_totp_secret($rawSecret), ':id' => $targetId]);
    $pdo->prepare('UPDATE admin_sessions SET revoked_at = NOW() WHERE admin_user_id = :id AND revoked_at IS NULL')->execute([':id' => $targetId]);
    admin_audit($admin, 'ADMIN_TOTP_RESET', 'ADMIN', (string)$targetId, null, null, $reason);
    json_response([
        'success' => true,
        'otpauth' => 'otpauth://totp/Ustanomi%20Admin:' . rawurlencode((string)$email) . '?secret=' . admin_base32_encode($rawSecret) . '&issuer=Ustanomi&digits=6&period=30',
    ]);
}

json_response(['success' => false, 'error' => 'UNKNOWN_ACTION'], 400);
