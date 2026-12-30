<?php
declare(strict_types=1);

// Only the named pro can opt in. Never infer a promise from profile data.
const WARRANTY_NONE = 'Ek garanti yok';
const WARRANTY_PRO = '6 ay usta işçilik garantisi';
const SERVICE_WARRANTIES = [
    WARRANTY_NONE => 'Ek garanti veren taraf, süre veya kapsam yoktur. Ek masraf ya da özel giderim taahhüdü bulunmaz. İşlerim üzerinden Destek seçeneğini kullanabilirsiniz. Yasal haklarınız saklıdır.',
    WARRANTY_PRO => 'Teklifi veren usta, teslimden itibaren 6 ay boyunca bu işteki işçilik kusurlarını yeniden çalışarak giderir. İşçilik ve yol masrafını usta karşılar. Malzeme kusurları ve kullanıcı kaynaklı hasarlar bu ek garantinin dışındadır. İşlerim üzerinden Destek seçeneğini kullanabilirsiniz. Yasal haklarınız saklıdır.',
];

function warranty_input(mixed $value): ?string
{
    if (!is_string($value)) {
        return null;
    }
    $label = trim($value);
    return $label === '' ? WARRANTY_NONE : (isset(SERVICE_WARRANTIES[$label]) ? $label : null);
}

function offer_has_warranty_claim(string $text): bool
{
    // Warranty terms belong in the selector, never in the quote's free text.
    return preg_match('/garant[iİıI]|güvence|warranty|guarantee/ui', $text) !== 0;
}

function offer_warranty_label(array $row): ?string
{
    $label = (string)($row['warranty_label'] ?? '');
    if (!isset(SERVICE_WARRANTIES[$label]) || offer_has_warranty_claim(
        ($row['estimated_duration'] ?? '') . ' ' . ($row['proposal_note'] ?? '')
    )) {
        return null;
    }
    return $label;
}
