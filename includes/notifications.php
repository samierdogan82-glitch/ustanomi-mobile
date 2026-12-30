<?php
declare(strict_types=1);
require_once __DIR__ . '/contact-redaction.php';

/**
 * In-app notifications. notify_user() writes to user_notifications; push
 * delivery (FCM/APNs) reads device_push_tokens and is sent by a worker once
 * Firebase credentials are configured, so a slow push never blocks a request.
 */

require_once __DIR__ . '/escrow-jobs.php'; // ESCROW_REVIEW_AFTER_DAYS

const USTANOMI_NOTIF_TYPES = [
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM', 'NEW_LEAD', 'MENTION', 'NEW_LIKE',
];

/**
 * Types a user may turn off (Ayarlar > Bildirimler). Offers, jobs, payments and
 * SYSTEM are not in the list: they always arrive. Order = how they are listed.
 */
const USTANOMI_NOTIF_MUTABLE = ['NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_LEAD', 'MENTION', 'NEW_LIKE'];

/** users.notif_muted (comma list) -> the known mutable types, in canonical order. */
function notif_muted_parse(?string $raw): array
{
    $given = array_map('trim', explode(',', (string)$raw));
    return array_values(array_filter(USTANOMI_NOTIF_MUTABLE, static fn(string $t): bool => in_array($t, $given, true)));
}

/** Marketplace events marketplace_notification() knows how to phrase. */
const USTANOMI_MARKETPLACE_EVENTS = [
    'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'LEAD_CANCELLED', 'LEAD_EXPIRED', 'NEW_LEAD_FOR_YOU',
    'JOB_STARTED', 'JOB_DONE', 'JOB_REVIEW_DUE', 'JOB_APPROVED', 'JOB_DISPUTED', 'JOB_RESOLVED',
    'KYC_APPROVED', 'KYC_REJECTED', 'PAYOUT_SENT',
];

/**
 * In-app routes a notification may open; mirrors flutter_app/lib/app/router.dart.
 * `*` stands for one numeric path segment. notification_deep_link_ok() accepts any
 * well-formed in-app path, this list is for the test suite and for documentation
 * of where marketplace notifications send the user.
 */
const USTANOMI_NOTIF_ROUTES = [
    '/jobs', '/jobs/*/dispute', '/profile', '/requests', '/requests/*/offers', '/requests/*/offer', '/messages', '/messages/*', '/notifications',
];

/** Only in-app routes are allowed as deep links (no external URLs). */
function notification_deep_link_ok(string $link): bool
{
    // Single leading slash only: "//host" would be read as another site.
    return $link === ''
        || (preg_match('#^/(?!/)[A-Za-z0-9/_.\-]{1,149}$#', $link) === 1 && !str_contains($link, '..'));
}

/** True when $link matches one of USTANOMI_NOTIF_ROUTES (`*` = one segment). */
function notification_route_known(string $link): bool
{
    foreach (USTANOMI_NOTIF_ROUTES as $route) {
        $re = '#^' . str_replace('\*', '[A-Za-z0-9_.\-]+', preg_quote($route, '#')) . '$#';
        if (preg_match($re, $link) === 1) {
            return true;
        }
    }
    return false;
}

/** 123456 kuruş -> "1.234,56 ₺" (same shape as calc_turkish_vat_kurus formatted_tl). */
function notification_money_tl(int $kurus): string
{
    return number_format($kurus / 100, 2, ',', '.') . ' ₺';
}

/**
 * Pure text for one marketplace event, addressed to the recipient (never the actor).
 *
 * $ctx keys (all optional, missing ones fall back to neutral wording):
 *   leadId, leadTitle, proName, customerName, priceKurus, jobCode, jobTitle,
 *   decision (JOB_RESOLVED: RELEASE_FULL_TO_PRO | PARTIAL_SETTLEMENT | FULL_REFUND_TO_CUSTOMER),
 *   refundKurus, payoutKurus, reason (KYC_REJECTED), city (NEW_LEAD_FOR_YOU).
 *
 * @param array<string,mixed> $ctx
 * @return array{type:string,title:string,body:string,deepLink:string}
 */
function marketplace_notification(string $event, array $ctx): array
{
    if (!in_array($event, USTANOMI_MARKETPLACE_EVENTS, true)) {
        throw new InvalidArgumentException('Unknown marketplace event: ' . $event);
    }
    $leadId   = max(0, (int)($ctx['leadId'] ?? 0));
    $lead     = mask_phone_numbers(trim((string)($ctx['leadTitle'] ?? '')));
    $pro      = trim((string)($ctx['proName'] ?? '')) ?: 'Bir uzman';
    $customer = trim((string)($ctx['customerName'] ?? '')) ?: 'Müşteri';
    $price    = (int)($ctx['priceKurus'] ?? 0);
    $job      = trim((string)($ctx['jobTitle'] ?? '')) ?: trim((string)($ctx['jobCode'] ?? ''));
    $jobLabel = $job === '' ? 'İş' : $job;
    $priceTxt = $price > 0 ? ' · ' . notification_money_tl($price) : '';
    $leadTxt  = $lead === '' ? 'Talebin' : $lead;

    switch ($event) {
        case 'NEW_OFFER':
            return [
                'type'     => 'NEW_OFFER',
                'title'    => 'Talebine yeni teklif geldi',
                'body'     => $pro . ' · ' . $leadTxt . $priceTxt,
                'deepLink' => '/requests/' . $leadId . '/offers',
            ];
        case 'OFFER_ACCEPTED':
            return [
                'type'     => 'OFFER_ACCEPTED',
                'title'    => 'Teklifin kabul edildi',
                'body'     => $leadTxt . $priceTxt . ' · Ödeme alındı. İş onaylanana kadar tutar PayTR\'de bekler.',
                'deepLink' => '/jobs',
            ];
        case 'OFFER_REJECTED':
            return [
                'type'     => 'OFFER_REJECTED',
                'title'    => 'Talep başka bir uzmana verildi',
                'body'     => $leadTxt . ' için teklifin seçilmedi. Yeni talepler seni bekliyor.',
                'deepLink' => '/requests/' . $leadId . '/offer',
            ];
        case 'LEAD_CANCELLED':
            return [
                'type'     => 'OFFER_REJECTED',
                'title'    => 'Talep iptal edildi',
                'body'     => $leadTxt . ' müşteri tarafından iptal edildi; teklifin kapandı. Yeni talepler seni bekliyor.',
                'deepLink' => '/requests',
            ];
        case 'LEAD_EXPIRED':
            return [
                'type'     => 'OFFER_REJECTED',
                'title'    => 'Talebin süresi doldu',
                'body'     => $leadTxt . ' için teklif süresi geçti; teklifin kapandı. Yeni talepler seni bekliyor.',
                'deepLink' => '/requests',
            ];
        case 'NEW_LEAD_FOR_YOU':
            // Direct hire: a customer addressed a lead to this pro alone.
            $city = trim((string)($ctx['city'] ?? ''));
            return [
                'type'     => 'NEW_LEAD',
                'title'    => 'Sana özel yeni talep',
                'body'     => $customer . ' · ' . $leadTxt . ($city === '' ? '' : ' · ' . $city) . ' · Bu talebi yalnızca sen görüyorsun, teklifini ver.',
                'deepLink' => '/requests/' . $leadId . '/offer',
            ];
        case 'JOB_STARTED':
            return [
                'type'     => 'JOB_STATUS',
                'title'    => 'Uzman işe başladı',
                'body'     => $pro . ' · ' . $jobLabel . ' · İş bitince ödemeyi onaylayabilir ya da itiraz edebilirsin.',
                'deepLink' => '/jobs',
            ];
        case 'JOB_DONE':
            return [
                'type'     => 'JOB_STATUS',
                'title'    => 'Uzman işi bitirdiğini bildirdi',
                'body'     => $pro . ' · ' . $jobLabel . ' · Teslimi onayla veya sorun bildir. ' . ESCROW_REVIEW_AFTER_DAYS . ' gün yanıt gelmezse iş incelemeye alınır.',
                'deepLink' => '/jobs',
            ];
        case 'JOB_REVIEW_DUE':
            return [
                'type'     => 'JOB_STATUS',
                'title'    => 'Teslim inceleme bekliyor',
                'body'     => $jobLabel . ' · Ödeme bekliyor. Teslimi kontrol edip onayla veya sorun bildir.',
                'deepLink' => '/jobs',
            ];
        case 'JOB_APPROVED':
            $payout = (int)($ctx['payoutKurus'] ?? 0);
            return [
                'type'     => 'JOB_STATUS',
                'title'    => 'İş onaylandı, ödeme serbest bırakıldı',
                'body'     => $customer . ' · ' . $jobLabel . ($payout > 0 ? ' · Hesabına ' . notification_money_tl($payout) . ' aktarılıyor.' : ''),
                'deepLink' => '/jobs',
            ];
        case 'JOB_DISPUTED':
            // jobCode carries the numeric id from escrow_jobs.php; the dispute
            // screen needs it, anything else falls back to the jobs list.
            $jobId = preg_match('/^[0-9]+$/', (string)($ctx['jobCode'] ?? '')) === 1 ? (int)$ctx['jobCode'] : 0;
            return [
                'type'     => 'JOB_STATUS',
                'title'    => 'İşe itiraz edildi',
                'body'     => $customer . ' · ' . $jobLabel . ' · Gerekçeyi oku ve yanıtla; Ustanomi ekibi belgeleri inceleyip karar verecek.',
                'deepLink' => $jobId > 0 ? '/jobs/' . $jobId . '/dispute' : '/jobs',
            ];
        case 'JOB_RESOLVED':
            $resolvedId = preg_match('/^[0-9]+$/', (string)($ctx['jobCode'] ?? '')) === 1 ? (int)$ctx['jobCode'] : 0;
            $decision = (string)($ctx['decision'] ?? '');
            $refund   = (int)($ctx['refundKurus'] ?? 0);
            $payout   = (int)($ctx['payoutKurus'] ?? 0);
            $detail   = match ($decision) {
                'RELEASE_FULL_TO_PRO'     => 'Ödemenin tamamı uzmana aktarılıyor.',
                'FULL_REFUND_TO_CUSTOMER' => 'Ödemenin tamamı müşteriye iade ediliyor.',
                'PARTIAL_SETTLEMENT'      => 'Kısmi uzlaşma: uzman ' . notification_money_tl($payout) . ', müşteri iadesi ' . notification_money_tl($refund) . '.',
                default                   => 'Karar ayrıntıları işlerim sayfasında.',
            };
            return [
                'type'     => 'JOB_STATUS',
                'title'    => 'İtiraz sonuçlandı',
                'body'     => $jobLabel . ' · ' . $detail,
                'deepLink' => $resolvedId > 0 ? '/jobs/' . $resolvedId . '/dispute' : '/jobs',
            ];
        case 'KYC_APPROVED':
            return [
                'type'     => 'SYSTEM',
                'title'    => 'Uzman doğrulaman onaylandı',
                'body'     => 'Artık taleplere teklif verebilirsin. Profilinde doğrulanmış uzman rozeti görünür.',
                'deepLink' => '/profile',
            ];
        case 'KYC_REJECTED':
            $reason = trim((string)($ctx['reason'] ?? ''));
            return [
                'type'     => 'SYSTEM',
                'title'    => 'Uzman doğrulaman reddedildi',
                'body'     => ($reason === '' ? 'Belgelerin yeterli bulunmadı.' : 'Neden: ' . $reason) . ' Profilinden yeniden başvurabilirsin.',
                'deepLink' => '/profile',
            ];
        case 'PAYOUT_SENT':
            // Payout batch marked paid (api/admin/finance.php payout_mark_paid).
            return [
                'type'     => 'JOB_STATUS',
                'title'    => 'Hakedişin bankaya gönderildi',
                'body'     => ($price > 0 ? notification_money_tl($price) . ' · ' : '') . 'IBAN\'ına banka transferi yapıldı.',
                'deepLink' => '/profile',
            ];
    }
    throw new InvalidArgumentException('Unknown marketplace event: ' . $event); // @codeCoverageIgnore
}

/**
 * Recipients of a marketplace event minus the actor: nobody is told about their
 * own action. Deduplicates and drops non-positive ids.
 *
 * @param list<int|string|null> $candidates
 * @return list<int>
 */
function marketplace_recipients(array $candidates, int $actorId): array
{
    $out = [];
    foreach ($candidates as $c) {
        $id = (int)($c ?? 0);
        if ($id > 0 && $id !== $actorId && !in_array($id, $out, true)) {
            $out[] = $id;
        }
    }
    return $out;
}

/**
 * marketplace_notification() + notify_user() for every recipient except $actorId.
 *
 * @param list<int|string|null> $recipients
 * @param array<string,mixed>   $ctx
 */
function notify_marketplace(PDO $pdo, array $recipients, int $actorId, string $event, array $ctx): void
{
    try {
        $n = marketplace_notification($event, $ctx);
    } catch (Throwable $e) {
        error_log('notify_marketplace failed: ' . get_debug_type($e));
        return;
    }
    // Money / job events may fall back to SMS when left unread (includes/sms-fallback.php).
    require_once __DIR__ . '/sms-fallback.php';
    $sms = sms_event_eligible($event);
    foreach (marketplace_recipients($recipients, $actorId) as $userId) {
        notify_user($pdo, $userId, $n['type'], $n['title'], $n['body'], $n['deepLink'], $sms);
    }
}

/**
 * "X videonu beğendi" for the post owner. One per (liker, post) per day:
 * like / unlike / like again must not ping the owner each time, so the
 * same title + link within 24 hours is skipped. Never for one's own post.
 */
function notify_like(PDO $pdo, int $ownerId, int $actorId, string $actorName, string $postTitle, string $link): void
{
    if ($ownerId <= 0 || $ownerId === $actorId) {
        return;
    }
    $title = (trim($actorName) !== '' ? trim($actorName) : 'Bir kullanıcı') . ' videonu beğendi';
    try {
        $q = $pdo->prepare(
            "SELECT 1 FROM user_notifications
             WHERE user_id = :u AND notif_type = 'NEW_LIKE' AND title = :t AND deep_link = :l
               AND created_at > (CURRENT_TIMESTAMP - INTERVAL 1 DAY) LIMIT 1"
        );
        $q->execute([':u' => $ownerId, ':t' => mb_substr($title, 0, 120), ':l' => $link]);
        if ($q->fetchColumn()) {
            return;
        }
    } catch (Throwable $e) {
        error_log('notify_like dedupe failed: ' . get_debug_type($e));
        return;
    }
    notify_user($pdo, $ownerId, 'NEW_LIKE', $title, mb_substr($postTitle, 0, 120), $link);
}

/** $sms = true marks the row for the SMS fallback worker (marketplace money / job events only). */
function notify_user(PDO $pdo, int $userId, string $type, string $title, string $body = '', string $link = '', bool $sms = false): void
{
    if ($userId <= 0 || !in_array($type, USTANOMI_NOTIF_TYPES, true) || !notification_deep_link_ok($link)) {
        return;
    }
    try {
        if (in_array($type, USTANOMI_NOTIF_MUTABLE, true)) {
            $m = $pdo->prepare('SELECT notif_muted FROM users WHERE id = :u');
            $m->execute([':u' => $userId]);
            $raw = $m->fetchColumn();
            if (in_array($type, notif_muted_parse(is_string($raw) ? $raw : null), true)) {
                return;
            }
        }
        $row = [
            ':u'  => $userId,
            ':t'  => $type,
            ':ti' => mb_substr($title, 0, 120),
            ':b'  => mb_substr($body, 0, 255),
            ':l'  => $link,
        ];
        $stored = false;
        if ($sms) {
            try {
                $pdo->prepare(
                    "INSERT INTO user_notifications (user_id, notif_type, title, body, deep_link, sms_state) VALUES (:u, :t, :ti, :b, :l, 'PENDING')"
                )->execute($row);
                $stored = true;
            } catch (PDOException $e) {
                // sms_state missing (migration not applied yet): the notification itself must still be stored.
                error_log('notify_user: sms_state unavailable, storing without it: ' . get_debug_type($e));
            }
        }
        if (!$stored) {
            $pdo->prepare(
                'INSERT INTO user_notifications (user_id, notif_type, title, body, deep_link) VALUES (:u, :t, :ti, :b, :l)'
            )->execute($row);
        }
        // Same row, also to the phone when a device is registered (SMS stays the fallback).
        push_enqueue($pdo, (int)$pdo->lastInsertId(), $userId);
    } catch (Throwable $e) {
        // A notification must never break the action that triggered it.
        error_log('notify_user failed: ' . get_debug_type($e));
    }
}

/**
 * Queues a push for an in-app notification, only when the user has a
 * registered device. Runs in the caller's transaction (a rolled-back action
 * pushes nothing); scripts/push-worker.php delivers it.
 */
function push_enqueue(PDO $pdo, int $notificationId, int $userId, ?string $now = null): void
{
    if ($notificationId <= 0 || $userId <= 0) {
        return;
    }
    $now ??= gmdate('Y-m-d H:i:s');
    try {
        $pdo->prepare(
            'INSERT INTO push_outbox (notification_id, user_id, next_attempt_at, created_at)
             SELECT :n, :u, :due, :created WHERE EXISTS (SELECT 1 FROM device_push_tokens WHERE user_id = :u2)'
        )->execute([':n' => $notificationId, ':u' => $userId, ':due' => $now, ':created' => $now, ':u2' => $userId]);
    } catch (Throwable $e) {
        // No outbox yet (migration pending): the in-app notification still stands.
        error_log('push_enqueue failed: ' . get_debug_type($e));
    }
}
