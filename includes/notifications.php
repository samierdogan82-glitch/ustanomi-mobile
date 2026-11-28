<?php
declare(strict_types=1);

/**
 * In-app notifications. notify_user() writes to user_notifications; push
 * delivery (FCM/APNs) reads device_push_tokens and is sent by a worker once
 * Firebase credentials are configured, so a slow push never blocks a request.
 */

const USTANOMI_NOTIF_TYPES = ['NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'JOB_STATUS', 'SYSTEM'];

/** Only in-app routes are allowed as deep links (no external URLs). */
function notification_deep_link_ok(string $link): bool
{
    // Single leading slash only: "//host" would be read as another site.
    return $link === ''
        || (preg_match('#^/(?!/)[A-Za-z0-9/_.\-]{1,149}$#', $link) === 1 && !str_contains($link, '..'));
}

function notify_user(PDO $pdo, int $userId, string $type, string $title, string $body = '', string $link = ''): void
{
    if ($userId <= 0 || !in_array($type, USTANOMI_NOTIF_TYPES, true) || !notification_deep_link_ok($link)) {
        return;
    }
    try {
        $pdo->prepare(
            'INSERT INTO user_notifications (user_id, notif_type, title, body, deep_link) VALUES (:u, :t, :ti, :b, :l)'
        )->execute([
            ':u'  => $userId,
            ':t'  => $type,
            ':ti' => mb_substr($title, 0, 120),
            ':b'  => mb_substr($body, 0, 255),
            ':l'  => $link,
        ]);
    } catch (Throwable $e) {
        // A notification must never break the action that triggered it.
        error_log('notify_user failed: ' . $e->getMessage());
    }
}
