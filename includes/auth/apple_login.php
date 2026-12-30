<?php
declare(strict_types=1);

require_once __DIR__ . '/../suspension.php';
require_once __DIR__ . '/../otp-login.php';

/**
 * Sign in with Apple: map a verified Apple subject to a Ustanomi user. The
 * user is found only through user_identities (never by e-mail), so an Apple
 * address that happens to match another account is not silently linked.
 */

const APPLE_PLACEHOLDER_EMAIL_DOMAIN = 'apple.ustanomi.invalid';
const APPLE_DEFAULT_DISPLAY_NAME = 'Ustanomi Üyesi';

/**
 * @param array{sub: string, email: ?string} $claims Output of apple_verify_identity_token().
 * @return array{id: int, role: string, created: bool, is_suspended: int, suspended_reason: ?string, full_name: string}
 */
function apple_login_resolve_user(PDO $pdo, array $claims, string $displayName): array
{
    $existing = apple_login_find($pdo, $claims['sub']);
    if ($existing !== null) {
        return $existing + ['created' => false];
    }

    $email = $claims['email'] ?? null;
    if ($email === null || apple_login_email_taken($pdo, $email)) {
        $email = 'apple_' . substr(hash('sha256', $claims['sub']), 0, 24) . '@' . APPLE_PLACEHOLDER_EMAIL_DOMAIN;
    }
    $name = trim($displayName) !== '' ? mb_substr(trim($displayName), 0, 150) : APPLE_DEFAULT_DISPLAY_NAME;

    $pdo->beginTransaction();
    try {
        $pdo->prepare(
            'INSERT INTO users (email, phone, password_hash, full_name, role, is_verified_master, is_active, created_at)
             VALUES (:email, "", :hash, :name, "CUSTOMER", 0, 1, NOW())'
        )->execute([':email' => $email, ':hash' => unusable_password_hash(), ':name' => $name]);
        $userId = (int)$pdo->lastInsertId();
        $pdo->prepare(
            'INSERT INTO user_identities (user_id, provider, provider_subject, email, last_login_at)
             VALUES (:u, "APPLE", :s, :e, NOW())'
        )->execute([':u' => $userId, ':s' => $claims['sub'], ':e' => $claims['email'] ?? null]);
        $pdo->commit();
    } catch (PDOException $e) {
        $pdo->rollBack();
        // Two first sign-ins raced: the other request created the identity.
        $raced = $e->getCode() === '23000' ? apple_login_find($pdo, $claims['sub']) : null;
        if ($raced === null) {
            throw $e;
        }
        return $raced + ['created' => false];
    }

    return ['id' => $userId, 'role' => 'CUSTOMER', 'created' => true, 'is_suspended' => 0, 'suspended_reason' => null, 'full_name' => $name];
}

/** @return array{id: int, role: string, is_suspended: int, suspended_reason: ?string, full_name: string}|null */
function apple_login_find(PDO $pdo, string $sub): ?array
{
    $stmt = $pdo->prepare(
        'SELECT u.id, u.role, u.is_active, u.is_suspended, u.suspended_reason, u.full_name, i.id AS identity_id
         FROM user_identities i JOIN users u ON u.id = i.user_id
         WHERE i.provider = "APPLE" AND i.provider_subject = :s
         LIMIT 1'
    );
    $stmt->execute([':s' => $sub]);
    $row = $stmt->fetch(PDO::FETCH_ASSOC);
    if ($row === false) {
        return null;
    }
    if ((int)$row['is_active'] !== 1) {
        throw new RuntimeException('ACCOUNT_INACTIVE');
    }
    $pdo->prepare('UPDATE user_identities SET last_login_at = NOW() WHERE id = :id')->execute([':id' => $row['identity_id']]);
    return [
        'id'               => (int)$row['id'],
        'role'             => (string)$row['role'],
        'is_suspended'     => (int)$row['is_suspended'],
        'suspended_reason' => $row['suspended_reason'] !== null ? (string)$row['suspended_reason'] : null,
        'full_name'        => (string)$row['full_name'],
    ];
}

function apple_login_email_taken(PDO $pdo, string $email): bool
{
    $stmt = $pdo->prepare('SELECT 1 FROM users WHERE email = :e LIMIT 1');
    $stmt->execute([':e' => $email]);
    return $stmt->fetchColumn() !== false;
}
