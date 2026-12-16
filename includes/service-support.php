<?php
declare(strict_types=1);

// No medical, identity or free-text evidence in this intake.
const SERVICE_SUPPORT = [
    'INJURY' => ['Yaralanma', 'Güvenlik ekibine iletildi ve bildiren kişiye dönüş yapıldı.'],
    'DAMAGE' => ['Hasar', 'Hasar giderildi ve bildiren kişi sonucu doğruladı.'],
    'REWORK' => ['Yeniden işçilik', 'İş yeniden yapıldı ve bildiren kişi sonucu doğruladı.'],
];

function support_summary(?string $snapshot): array
{
    $offer = json_decode($snapshot ?? '', true)['offer'] ?? [];
    if (!is_string($offer['warrantyTerms'] ?? null)) {
        return ['warranty' => 'Eski kayıt. Onaylanan belgeyi inceleyin.', 'terms' => ''];
    }
    return ['warranty' => $offer['warranty'], 'terms' => $offer['warrantyTerms']];
}

function support_history(PDO $pdo, int $job, int $reporter): array
{
    $cases = $pdo->prepare('SELECT id, kind, opened_at, resolved_at, outcome
        FROM service_support_cases WHERE job_id = ? AND reporter_id = ? ORDER BY id DESC');
    $cases->execute([$job, $reporter]);
    return $cases->fetchAll();
}
