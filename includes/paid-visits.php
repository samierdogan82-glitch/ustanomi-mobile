<?php
declare(strict_types=1);

require_once __DIR__ . '/notifications.php';
require_once __DIR__ . '/consent.php';
require_once __DIR__ . '/lead-schedule.php';

const EARLY_VISIT_TEXT = 'Bu işin cayma süresi dolmadan başlamasını istiyorum. Onayımla hizmete başlandığında cayma hakkımı kullanamayabileceğimi anladım. İş başlayana kadar tam iade ile iptal edebilirim.';

// All writers hold the service_requests row lock, including start and finance.
const VISIT_COLUMNS = 'r.visit_issue, r.visit_at, r.visit_end_at, r.visit_offer_at, r.visit_offer_by, r.visit_revision, r.visit_changed_at,
    r.visit_early_until, r.visit_consent';
const VISIT_REFUNDS = ['CANCELLED', 'PRO_ABSENT'];

final class VisitConflict extends RuntimeException {}

/** True when job $requestId already has a PENDING/EXECUTING approval (call under the job's row lock). */
function admin_job_has_open_approval(PDO $pdo, int $requestId): bool
{
    $q = $pdo->prepare("SELECT 1 FROM admin_dual_approvals WHERE service_request_id = :r AND status IN ('PENDING', 'EXECUTING') LIMIT 1");
    $q->execute([':r' => $requestId]);
    return (bool)$q->fetchColumn();
}

function visit_needs_consent(array $job): bool
{
    return $job['visit_consent'] === null && $job['visit_early_until'] > gmdate('Y-m-d H:i:s');
}

function visit_details(array $row): array
{
    $utc = static fn (?string $time): ?string => $time === null ? null : str_replace(' ', 'T', $time) . 'Z';
    return [
        'early_until' => $utc($row['visit_early_until']),
        'early_prompt' => visit_needs_consent($row) ? ['text' => EARLY_VISIT_TEXT, 'version' => USTANOMI_TERMS_VERSION] : null,
        'consent' => $row['visit_consent'] === null ? null : json_decode($row['visit_consent'], true, 8, JSON_THROW_ON_ERROR),
        'issue' => $row['visit_issue'],
        'at' => $utc($row['visit_at']),
        'end_at' => $utc($row['visit_end_at'] ?? null),
        'offer_at' => $utc($row['visit_offer_at']),
        'offer_by' => $row['visit_offer_by'] === null ? null : (int)$row['visit_offer_by'],
        'revision' => (int)$row['visit_revision'],
        'changed_at' => $utc($row['visit_changed_at']),
    ];
}

function visit_guard(PDO $pdo, array $job, string $target): void
{
    if (admin_job_has_open_approval($pdo, (int)$job['id'])) {
        throw new VisitConflict('Finans onayı bekleniyor. İşlemler geçici olarak durduruldu.');
    }
    if ($job['escrow_status'] !== 'FUNDS_HELD_IN_POOL') {
        throw new VisitConflict('Yalnızca ödemesi alınan ve henüz başlamayan işler değiştirilebilir.');
    }
    if (in_array($job['visit_issue'], VISIT_REFUNDS, true)) {
        throw new VisitConflict('İş iptal edildi. Tam iade işlemi bekleniyor.');
    }
    if ($target === 'WORK_IN_PROGRESS' && visit_needs_consent($job)) {
        throw new VisitConflict('Erken başlamak için müşterinin bu işe özel onayı gerekiyor.');
    }
    if ($target === 'WORK_IN_PROGRESS' && ($job['visit_issue'] !== null || $job['visit_offer_at'] !== null
        || $job['visit_at'] > gmdate('Y-m-d H:i:s'))) {
        throw new VisitConflict('Randevu henüz kesinleşmedi veya başlama saati gelmedi.');
    }
}

function visit_notify(PDO $pdo, array $job, string $title, string $body): void
{
    foreach (array_unique([(int)$job['customer_id'], (int)$job['master_id']]) as $id) {
        notify_user($pdo, $id, 'JOB_STATUS', $title, '#' . $job['id'] . ' · ' . $body, '/jobs');
    }
}

function visit_change(PDO $pdo, array $job, int $actor, array $payload): void
{
    $customer = (int)$job['customer_id'] === $actor;
    $op = $payload['operation'] ?? null;
    $issue = $job['visit_issue'];
    $offer = $job['visit_offer_at'];
    $by = $job['visit_offer_by'];
    $at = $job['visit_at'];
    $end = $job['visit_end_at'] ?? null;
    $now = gmdate('Y-m-d H:i:s');
    if ((!$customer && (int)$job['master_id'] !== $actor) || (!$customer && $op === 'EARLY_START')
        || (!$customer && in_array($op, VISIT_REFUNDS, true)) || ($customer && $op === 'CUSTOMER_ABSENT')) {
        throw new DomainException('Bu işlem için yetkiniz yok.');
    }
    visit_guard($pdo, $job, 'VISIT');
    if (($payload['revision'] ?? null) !== (int)$job['visit_revision']) {
        throw new VisitConflict('Randevu değişti. İşleri yenileyip tekrar deneyin.');
    }
    if (in_array($op, ['PRO_ABSENT', 'CUSTOMER_ABSENT'], true) && $at > $now) {
        throw new VisitConflict('Randevu saati gelmeden gelmeme bildirilemez.');
    }
    if ($op === 'EARLY_START') {
        if (!visit_needs_consent($job) || ($payload['version'] ?? null) !== USTANOMI_TERMS_VERSION
            || ($payload['text'] ?? null) !== EARLY_VISIT_TEXT) {
            throw new VisitConflict('Onay metni veya süresi değişti. Listeyi yenileyin.');
        }
        $record = ['job_id' => (int)$job['id'], 'customer_id' => $actor, 'version' => USTANOMI_TERMS_VERSION,
            'text' => EARLY_VISIT_TEXT, 'accepted_at' => gmdate('Y-m-d\TH:i:s\Z')];
        $pdo->prepare('UPDATE service_requests SET visit_consent = ?, visit_revision = visit_revision + 1 WHERE id = ?')
            ->execute([json_encode($record, JSON_THROW_ON_ERROR), $job['id']]);
        visit_notify($pdo, $job, 'Erken başlama onayı alındı', 'Randevu koşulları ve işe başlamadan iptal hakkı korunur.');
        return;
    }
    if (in_array($op, VISIT_REFUNDS, true)) {
        $issue = $op;
        $offer = $by = null;
        $title = $op === 'PRO_ABSENT' ? 'Usta gelmedi, iş iptal edildi' : 'Müşteri işi iptal etti';
        $body = notification_money_tl((int)$job['agreed_amount_cents']) . ' tutarında tam iade bekleniyor. İş başlatılamaz.';
    } elseif ($op === 'CUSTOMER_ABSENT' && $issue === null) {
        $issue = $op;
        $offer = $by = null;
        $title = 'Müşteri adreste bulunamadı';
        $body = 'Ödeme PayTR\'de bekliyor. Yeni bir tarih önerin veya destekle iletişime geçin.';
    } elseif ($op === 'PROPOSE' && $offer === null) {
        $stamp = $payload['timestamp'] ?? null;
        if (!is_int($stamp) || $stamp <= time() || $stamp > 253402300799) {
            throw new VisitConflict('İleri bir tarih ve saat seçin.');
        }
        $offer = gmdate('Y-m-d H:i:s', $stamp);
        $by = $actor;
        $title = 'Yeni randevu önerisi';
        $body = 'Diğer tarafın onayı gerekiyor. Tarihi İşlerim ekranından kontrol edin.';
    } elseif ($offer !== null && $op === 'ACCEPT' && (int)$by !== $actor) {
        if ($offer <= $now) {
            throw new VisitConflict('Önerilen saat geçti. Öneriyi reddedip yeni bir saat belirleyin.');
        }
        $end = visit_reschedule_end($pdo, $job, $offer);
        $at = $offer;
        $offer = $by = $issue = null;
        $title = 'Yeni randevu onaylandı';
        $body = 'İşlerim ekranında yeni saati görebilirsiniz. Ödeme, iş onaylanana kadar PayTR\'de bekler.';
    } elseif ($offer !== null && ($op === 'DECLINE' || $op === 'WITHDRAW')
        && (($op === 'WITHDRAW') === ((int)$by === $actor))) {
        $offer = $by = null;
        $title = $op === 'WITHDRAW' ? 'Öneri geri çekildi' : 'Öneri reddedildi';
        $body = 'Önceki randevu durumu korundu. Ödeme, iş onaylanana kadar PayTR\'de bekler.';
    } else {
        throw new VisitConflict('Bu işlem randevunun mevcut durumunda yapılamaz.');
    }
    $pdo->prepare('UPDATE service_requests SET visit_issue = ?, visit_at = ?, visit_end_at = ?, visit_offer_at = ?,
        visit_offer_by = ?, visit_changed_at = UTC_TIMESTAMP(), visit_revision = visit_revision + 1 WHERE id = ?')
        ->execute([$issue, $at, $end, $offer, $by, $job['id']]);
    visit_notify($pdo, $job, $title, $body);
}
