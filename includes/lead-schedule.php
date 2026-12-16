<?php
declare(strict_types=1);

// The form sends Unix seconds, with the selected wall clock in Europe/Istanbul.
function lead_schedule_input(array $data, int $now): array
{
    $city = is_string($data['city'] ?? null) ? trim($data['city']) : '';
    $district = is_string($data['district'] ?? null) ? trim($data['district']) : '';
    $areas = json_decode(file_get_contents(__DIR__ . '/lead-areas.json'), true, 8, JSON_THROW_ON_ERROR);
    if (!isset($areas[$city]) || !preg_match("/^(?:19 )?[\p{L}][\p{L} .'-]{1,79}$/uD", $district)
        || ($areas[$city] && !in_array($district, $areas[$city], true))) {
        throw new InvalidArgumentException('Şehir ve ilçe seçimini kontrol edin.');
    }
    $start = $data['slotStart'] ?? null;
    $end = $data['slotEnd'] ?? null;
    if (!is_int($start) || !is_int($end) || $start <= $now || $end <= $start
        || $end > 253402289999 || $start % 60 || $end % 60
        || intdiv($start + 10800, 86400) !== intdiv($end + 10800, 86400)) {
        throw new InvalidArgumentException('Aynı gün içinde ileri bir başlangıç ve bitiş saati seçin.');
    }
    $budget = $data['budgetKurus'] ?? null;
    if ($budget !== null && (!is_int($budget) || $budget <= 0 || $budget > 1000000000)) {
        throw new InvalidArgumentException('Bütçe en fazla 10.000.000 TL olabilir. Tutarı kontrol edin.');
    }
    $address = is_string($data['privateAddress'] ?? null) ? trim($data['privateAddress']) : '';
    if (mb_strlen($address) < 8 || mb_strlen($address) > 360 || preg_match('/[\x00-\x1F]/', $address)) {
        throw new InvalidArgumentException('Özel adres alanına 8–360 karakterlik hizmet adresini yazın.');
    }
    $normalize = static fn(string $v): string => preg_replace('/[^\pL\pN]/u', '', mb_strtolower($v));
    $private = $normalize($address);
    if (mb_strlen($private) < 5) {
        throw new InvalidArgumentException('Hizmet adresini kontrol edin.');
    }
    foreach (['serviceTitle', 'category', 'details', 'urgency', 'district'] as $field) {
        $public = $data[$field] ?? '';
        if (!is_string($public) || str_contains($normalize($public), $private)
            || preg_match('/\b(?:sokağı\b|caddesi\b|mahallesi\b|sokak\s+(?:no|\d)|sk\.|cad\.|daire\s*\d+|no\s*:\s*\d+)/iu', $public)) {
            throw new InvalidArgumentException('Açık adresi yalnızca özel adres alanına yazın.');
        }
    }
    return ['district' => $district, 'slot_start' => gmdate('Y-m-d H:i:s', $start),
        'slot_end' => gmdate('Y-m-d H:i:s', $end), 'budget_kurus' => $budget, 'private_address' => $address];
}

function lead_schedule_public(array $row): array
{
    $epoch = static fn(?string $v): ?int => $v === null ? null : strtotime($v . ' UTC');
    return ['district' => $row['district'] ?? '', 'slotStart' => $epoch($row['slot_start'] ?? null),
        'slotEnd' => $epoch($row['slot_end'] ?? null),
        'budgetKurus' => isset($row['budget_kurus']) ? (int)$row['budget_kurus'] : null];
}

// [start, end) permits adjacent bookings. A legacy appointment has no end.
const VISIT_BUSY_SQL = "b.escrow_status IN ('PENDING_PAYMENT','FUNDS_HELD_IN_POOL','WORK_IN_PROGRESS','DISPUTED')
    AND b.visit_at IS NOT NULL";
const VISIT_END_SQL = 'COALESCE(b.visit_end_at, DATE_ADD(b.visit_at, INTERVAL 1 HOUR))';

// One predicate for discovery, targeted delivery, photos, bids and checkout.
// A profile with no district must never match a scheduled on-site lead.
const LEAD_MATCH_SQL = "EXISTS (
    SELECT 1 FROM users u LEFT JOIN pro_social_profiles p ON p.user_id = u.id
    WHERE u.id = :match_pro AND u.role = 'MASTER' AND u.is_verified_master = 1
      AND u.is_active = 1 AND u.is_suspended = 0 AND u.id <> leads.owner_customer_id
      AND (leads.target_pro_user_id IS NULL OR leads.target_pro_user_id = u.id)
      AND NOT EXISTS (SELECT 1 FROM user_blocks x
          WHERE (x.blocker_user_id = u.id AND x.blocked_user_id = leads.owner_customer_id)
             OR (x.blocked_user_id = u.id AND x.blocker_user_id = leads.owner_customer_id))
      AND (leads.slot_start IS NULL OR (
          leads.slot_start > UTC_TIMESTAMP() AND p.city = leads.city AND p.district = leads.district
          AND p.work_mode IN ('ONSITE','HYBRID')
          AND (p.availability_mode IN ('OPEN','ON_DUTY_24_7') OR (p.availability_mode = 'AUTO'
              AND TIME(DATE_ADD(leads.slot_start, INTERVAL 3 HOUR)) >= MAKETIME(p.open_hour,0,0)
              AND TIME(DATE_ADD(leads.slot_end, INTERVAL 3 HOUR)) <= MAKETIME(p.close_hour,0,0)))
          AND NOT EXISTS (SELECT 1 FROM service_requests b WHERE b.master_id = u.id AND " . VISIT_BUSY_SQL . "
              AND b.visit_at < leads.slot_end AND " . VISIT_END_SQL . " > leads.slot_start)
      ))
)";

function lead_matches_pro(PDO $pdo, int $id, int $pro): bool
{
    $q = $pdo->prepare('SELECT 1 FROM leads WHERE id = :lead AND ' . LEAD_MATCH_SQL);
    $q->execute([':lead' => $id, ':match_pro' => $pro]);
    return (bool)$q->fetchColumn();
}

// Writers serialize on the pro user row, then read the latest committed
// calendar (READ COMMITTED). Pending payment holds the interval too.
function visit_reschedule_end(PDO $pdo, array $job, string $start): string
{
    $lock = $pdo->prepare('SELECT id FROM users WHERE id = ? FOR UPDATE');
    $lock->execute([$job['master_id']]);
    if (!$lock->fetchColumn()) {
        throw new VisitConflict('Usta bulunamadı.');
    }
    $seconds = isset($job['visit_at'], $job['visit_end_at'])
        ? strtotime($job['visit_end_at'] . ' UTC') - strtotime($job['visit_at'] . ' UTC') : 3600;
    $end = gmdate('Y-m-d H:i:s', strtotime($start . ' UTC') + $seconds);
    $q = $pdo->prepare('SELECT 1 FROM service_requests b WHERE b.master_id = ? AND b.id <> ? AND '
        . VISIT_BUSY_SQL . ' AND b.visit_at < ? AND ' . VISIT_END_SQL . ' > ? LIMIT 1');
    $q->execute([$job['master_id'], $job['id'], $end, $start]);
    if ($q->fetchColumn()) {
        throw new VisitConflict('Ustanın bu saat aralığında başka bir randevusu var.');
    }
    return $end;
}
