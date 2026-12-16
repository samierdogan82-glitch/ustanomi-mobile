<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/consent.php';

function verify_warranty(bool $ok, string $name): void
{
    if (!$ok) {
        throw new RuntimeException($name);
    }
    echo "PASS $name\n";
}
verify_warranty(warranty_input('  ') === WARRANTY_NONE, 'empty cannot opt in');
verify_warranty(warranty_input(WARRANTY_PRO) === WARRANTY_PRO, 'pro opt-in');
verify_warranty(warranty_input('6 Ay İşçilik Garantisi') === null, 'old wording requires new terms');
verify_warranty(offer_has_warranty_claim('USTANOMİ GARANTİSİ') && offer_has_warranty_claim('24 ay garanti'), 'no claims in notes');
$source = file_get_contents(__DIR__ . '/../../flutter_app/lib/features/legal/legal_texts.dart');
foreach (SERVICE_WARRANTIES as $label => $terms) {
    verify_warranty(str_contains($source, "'$label':") && str_contains($source, "'$terms'"), "app and API terms $label");
    $snap = checkout_agreement_snapshot(['id'=>1],['id'=>1, 'pro_user_id'=>2, 'warranty_label'=>$label],
        3,'Test',10000,['master'=>8800,'commission'=>1200],USTANOMI_TERMS_VERSION,'2026-12-15 10:00:00');
    verify_warranty($snap['offer']['warrantyTerms'] === $terms, 'snapshot freezes terms');
    $hash = checkout_agreement_hash($snap);
    $snap['offer']['warrantyTerms'] = '';
    verify_warranty($hash !== checkout_agreement_hash($snap), 'hash protects terms');
}
