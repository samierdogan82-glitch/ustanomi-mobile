<?php

declare(strict_types=1);

/**
 * SMS fallback for money / job notifications. Push delivery does not exist
 * yet, so a pro who does not open the app never learns that an offer was
 * accepted. notify_marketplace() marks the events below PENDING; the cron
 * worker scripts/sms-fallback.php sends one SMS when the notification is
 * still unread after a delay. Social events never become an SMS.
 *
 * Off unless USTANOMI_SMS_FALLBACK=1. Pure decision logic here, tested
 * without a DB in tests/php/sms_fallback_test.php.
 */

/** Marketplace events worth an SMS (money moved or a decision is needed). */
const USTANOMI_SMS_EVENTS = ['NEW_OFFER', 'OFFER_ACCEPTED', 'JOB_APPROVED', 'JOB_DISPUTED', 'JOB_RESOLVED', 'PAYOUT_SENT'];

const SMS_FALLBACK_DELAY_MINUTES = 10;
const SMS_FALLBACK_DAILY_LIMIT = 3;
/** Older than this and still pending: the moment has passed, never sent. */
const SMS_FALLBACK_STALE_HOURS = 24;

function sms_fallback_enabled(): bool
{
    return getenv('USTANOMI_SMS_FALLBACK') === '1';
}

function sms_event_eligible(string $event): bool
{
    return in_array($event, USTANOMI_SMS_EVENTS, true);
}

/**
 * One GSM-7 segment: Turkish letters transliterated (a Unicode SMS is 70
 * chars per segment and costs double), title only: no amounts, names of
 * other people or message bodies.
 */
function sms_fallback_text(string $title): string
{
    $map = ['ç' => 'c', 'Ç' => 'C', 'ğ' => 'g', 'Ğ' => 'G', 'ı' => 'i', 'İ' => 'I', 'ö' => 'o', 'Ö' => 'O', 'ş' => 's', 'Ş' => 'S', 'ü' => 'u', 'Ü' => 'U'];
    $t = strtr(trim($title), $map);
    $t = trim((string)preg_replace('/[^\x20-\x7E]/', '', $t));
    $t = rtrim(mb_substr($t, 0, 110), ' .');
    return 'Ustanomi: ' . ($t === '' ? 'Yeni bildiriminiz var' : $t) . '. Ayrinti uygulamada.';
}

/**
 * What the worker does with one PENDING notification.
 * $n: is_read, created (unix). $user: is_active, is_suspended, sms_fallback, phone (or null when gone).
 *
 * @return 'WAIT'|'SEND'|'SKIP_READ'|'SKIP_STALE'|'SKIP_USER'|'SKIP_OPTOUT'|'SKIP_PHONE'|'SKIP_QUOTA'|'SKIP_DUPLICATE'
 */
function sms_fallback_decision(array $n, ?array $user, int $sentLast24h, bool $duplicate, int $now, int $delayMinutes = SMS_FALLBACK_DELAY_MINUTES): string
{
    if ((int)($n['is_read'] ?? 0) === 1) {
        return 'SKIP_READ';
    }
    $age = $now - (int)$n['created'];
    if ($age > SMS_FALLBACK_STALE_HOURS * 3600) {
        return 'SKIP_STALE';
    }
    if ($user === null || (int)($user['is_active'] ?? 0) !== 1 || (int)($user['is_suspended'] ?? 0) === 1) {
        return 'SKIP_USER';
    }
    if ((int)($user['sms_fallback'] ?? 1) !== 1) {
        return 'SKIP_OPTOUT';
    }
    if (!sms_fallback_phone_ok((string)($user['phone'] ?? ''))) {
        return 'SKIP_PHONE';
    }
    if ($age < $delayMinutes * 60) {
        return 'WAIT';
    }
    if ($duplicate) {
        return 'SKIP_DUPLICATE';
    }
    if ($sentLast24h >= SMS_FALLBACK_DAILY_LIMIT) {
        return 'SKIP_QUOTA';
    }
    return 'SEND';
}

/** Turkish mobile in E.164 (+905xxxxxxxxx): the only numbers we text. */
function sms_fallback_phone_ok(string $phone): bool
{
    return preg_match('/^\+905\d{9}$/', $phone) === 1;
}

/**
 * One worker pass. Returns counts per outcome. $send(phone, text): bool.
 * At most once: the row is committed as SENT before the provider is called
 * (a crash in between loses that SMS rather than sending it twice); a
 * provider failure then turns it into FAILED, which is never retried.
 * $apply = false decides and reports only (--dry-run).
 */
function sms_fallback_run(PDO $pdo, callable $send, int $now, int $delayMinutes = SMS_FALLBACK_DELAY_MINUTES, int $limit = 50, bool $apply = true): array
{
    $out = [];
    $ids = $pdo->query(
        "SELECT id FROM user_notifications WHERE sms_state = 'PENDING' ORDER BY id ASC LIMIT " . max(1, $limit)
    )->fetchAll(PDO::FETCH_COLUMN);
    foreach ($ids as $id) {
        $pdo->beginTransaction();
        try {
            $q = $pdo->prepare(
                "SELECT n.id, n.user_id, n.title, n.deep_link, n.is_read, UNIX_TIMESTAMP(n.created_at) AS created, n.sms_state,
                        u.is_active, u.is_suspended, u.sms_fallback, u.phone
                 FROM user_notifications n LEFT JOIN users u ON u.id = n.user_id
                 WHERE n.id = :id FOR UPDATE"
            );
            $q->execute([':id' => (int)$id]);
            $n = $q->fetch();
            if (!$n || $n['sms_state'] !== 'PENDING') {
                $pdo->commit();
                continue;
            }
            $c = $pdo->prepare("SELECT COUNT(*) FROM user_notifications WHERE user_id = :u AND sms_state = 'SENT' AND sms_at > FROM_UNIXTIME(:t)");
            $c->execute([':u' => (int)$n['user_id'], ':t' => $now - 86400]);
            $sent24 = (int)$c->fetchColumn();
            $d = $pdo->prepare("SELECT 1 FROM user_notifications WHERE user_id = :u AND sms_state = 'SENT' AND title = :ti AND deep_link = :l AND sms_at > FROM_UNIXTIME(:t) LIMIT 1");
            $d->execute([':u' => (int)$n['user_id'], ':ti' => (string)$n['title'], ':l' => (string)$n['deep_link'], ':t' => $now - 86400]);
            $user = $n['is_active'] === null ? null : $n;
            $decision = sms_fallback_decision($n, $user, $sent24, (bool)$d->fetchColumn(), $now, $delayMinutes);

            if ($decision === 'WAIT') {
                $pdo->commit();
                $out['WAIT'] = ($out['WAIT'] ?? 0) + 1;
                continue;
            }
            $mark = $pdo->prepare('UPDATE user_notifications SET sms_state = :s, sms_at = FROM_UNIXTIME(:t) WHERE id = :id');
            if ($apply) {
                $mark->execute([':s' => $decision === 'SEND' ? 'SENT' : 'SKIPPED', ':t' => $now, ':id' => (int)$n['id']]);
            }
            $pdo->commit();
            if ($decision === 'SEND') {
                $ok = $send((string)$n['phone'], sms_fallback_text((string)$n['title']));
                if (!$ok && $apply) {
                    $mark->execute([':s' => 'FAILED', ':t' => $now, ':id' => (int)$n['id']]);
                }
                $decision = $ok ? 'SENT' : 'FAILED';
            }
            $out[$decision] = ($out[$decision] ?? 0) + 1;
        } catch (Throwable $e) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $e;
        }
    }
    return $out;
}
