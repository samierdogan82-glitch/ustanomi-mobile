<?php
declare(strict_types=1);
require_once __DIR__ . '/service-warranty.php';
require_once __DIR__ . '/contact-redaction.php';

const QUOTE_PARTS = ['laborKurus', 'materialKurus', 'travelKurus', 'taxKurus'];

function quote_input(array $input): array
{
    $parts = [];
    foreach (QUOTE_PARTS as $field) {
        $v = $input[$field] ?? null;
        if (!is_int($v) || $v < 0 || $v > 1000000000) {
            throw new InvalidArgumentException('Fiyat kalemlerini negatif olmayan tam kuruş olarak girin.');
        }
        $parts[$field] = $v;
    }
    $total = array_sum($parts);
    $hours = $input['validHours'] ?? null;
    $kind = $input['kind'] ?? null;
    $excluded = is_string($input['exclusions'] ?? null) ? mask_phone_numbers(trim($input['exclusions'])) : '';
    if ($total < 1000 || $total > 1000000000 || ($input['totalKurus'] ?? null) !== $total) {
        throw new InvalidArgumentException('Toplam fiyat, kalemlerin toplamına eşit ve 10–10.000.000 TL aralığında olmalı.');
    }
    if (!is_int($hours) || $hours < 1 || $hours > 336 || !in_array($kind, ['ESTIMATE','FINAL'], true)) {
        throw new InvalidArgumentException('Fiyat türü ve 1–336 saat arasında geçerlilik süresi seçin.');
    }
    if ($excluded === '' || mb_strlen($excluded) > 500 || offer_has_warranty_claim($excluded)) {
        throw new InvalidArgumentException('Kapsam dışı işleri yazın. Garanti için ayrı alanı kullanın.');
    }
    return $parts + ['totalKurus'=>$total, 'kind'=>$kind, 'validHours'=>$hours, 'exclusions'=>$excluded];
}

function quote_store(PDO $pdo, int $id, int $number, array $data, ?string $leadExpiry,
    ?int $base = null, string $note = '', ?int $source = null): void
{
    $until = gmdate('Y-m-d H:i:s', time() + 3600 * $data['validHours']);
    if ($leadExpiry !== null) {
        $until = min($until, $leadExpiry);
    }
    if ($until <= gmdate('Y-m-d H:i:s')) {
        throw new DomainException('Talep süresi doldu.');
    }
    $pdo->prepare('INSERT INTO offer_versions
        (offer_id,revision,base_revision,status,kind,labor_kurus,material_kurus,travel_kurus,tax_kurus,
         total_kurus,exclusions,change_note,source_message_id,valid_until)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)')->execute([
        $id,$number,$base,$base === null ? 'CURRENT' : 'PROPOSED',$data['kind'],
        $data['laborKurus'],$data['materialKurus'],$data['travelKurus'],$data['taxKurus'],
        $data['totalKurus'],$data['exclusions'],$note,$source,$until
    ]);
}

function quote_view(array $r): array
{
    $utc = static fn(string $d): int => (int)strtotime($d . ' UTC');
    return [
        'version'=>(int)$r['revision'], 'baseVersion'=>(int)$r['base_revision'],
        'kind'=>$r['kind'], 'status'=>$r['status'], 'validUntil'=>$utc($r['valid_until']),
        'laborKurus'=>(int)$r['labor_kurus'], 'materialKurus'=>(int)$r['material_kurus'],
        'travelKurus'=>(int)$r['travel_kurus'], 'taxKurus'=>(int)$r['tax_kurus'],
        'totalKurus'=>(int)$r['total_kurus'], 'exclusions'=>mask_phone_numbers($r['exclusions']), 'changeNote'=>mask_phone_numbers($r['change_note']),
        'decidedAt'=>$r['decided_at'] === null ? null : $utc($r['decided_at']),
        'slotStart'=>$r['slot_start'] === null ? null : $utc($r['slot_start']),
        'slotEnd'=>$r['slot_end'] === null ? null : $utc($r['slot_end']),
    ];
}

// Query only IDs from an already authorized projection. The version row is
// authoritative even if an approval committed between the two list reads.
function quote_attach(PDO $pdo, array $offers, bool $lock = false): array
{
    if (!$offers) {
        return [];
    }
    $ids = array_column($offers,'offerId');
    $marks = implode(',', array_fill(0,count($ids),'?'));
    $q = $pdo->prepare("SELECT v.*, l.slot_start,l.slot_end,l.target_pro_user_id,l.owner_customer_id
        FROM offer_versions v JOIN pro_offers o ON o.id=v.offer_id JOIN leads l ON l.id=o.lead_id
        WHERE v.offer_id IN ($marks) ORDER BY v.offer_id,v.revision" . ($lock ? ' FOR UPDATE' : ''));
    $q->execute($ids);
    $all = [];
    foreach ($q as $row) {
        $id = (int)$row['offer_id'];
        $version = quote_view($row);
        $all[$id]['versions'][] = $version;
        $all[$id]['direct'] = $row['target_pro_user_id'] !== null;
        $all[$id]['customerId'] = (int)$row['owner_customer_id'];
        if ($row['status'] === 'CURRENT') {
            $all[$id]['quote'] = $version;
        } elseif ($row['status'] === 'PROPOSED') {
            $all[$id]['proposal'] = $version;
        }
    }
    foreach ($offers as &$offer) {
        $offer += $all[$offer['offerId']] ?? [];
        if (isset($offer['quote'])) {
            $offer['offerVersion'] = $offer['quote']['version'];
            $offer['totalKurus'] = $offer['quote']['totalKurus'];
            $offer['priceTl'] = $offer['totalKurus'] / 100;
        }
    }
    return $offers;
}

function quote_for_payment(array $offer, array $payload, int $now): array
{
    $current = $offer['quote'] ?? null;
    if (!$current || $current['status'] !== 'CURRENT' || ($payload['offerVersion'] ?? null) !== $current['version']
        || ($payload['totalKurus'] ?? null) !== $current['totalKurus']
        || (int)$offer['price_kurus'] !== $current['totalKurus']) {
        throw new DomainException('Fiyat sürümü değişti. Teklifleri yenileyip güncel tutarı kontrol edin.');
    }
    if ($current['kind'] !== 'FINAL' || $current['validUntil'] <= $now) {
        throw new DomainException('Geçerli bir kesin fiyat için ustadan yeni teklif isteyin.');
    }
    if (($offer['proposal']['validUntil'] ?? 0) > $now) {
        throw new DomainException('Ödeme öncesinde fiyat değişikliğini onaylayın veya reddedin.');
    }
    return $current;
}
