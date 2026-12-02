<?php
declare(strict_types=1);

/**
 * Live-stream gifts. Each profession cluster has its own ladder (cheap tool ->
 * legend item, e.g. car mechanics: Buji -> ... -> Altın Piston); two universal
 * gifts work on every stream. Names and artwork are Ustanomi's own.
 *
 * Prices are in jeton (1 jeton = 50 kuruş, UstanomiDomain.liveCoinValueKurus).
 * cluster 'ALL' = universal. Tiers match live_gift_transactions.gift_tier.
 */

const LIVE_GIFT_CATALOG = [
    // Universal
    'THANKS'            => ['cluster' => 'ALL',               'title' => 'Teşekkürler',     'tier' => 'STANDARD', 'coins' => 1],
    'APPLAUSE'          => ['cluster' => 'ALL',               'title' => 'Alkış',           'tier' => 'STANDARD', 'coins' => 5],
    // Ev & teknik
    'SPIRIT_LEVEL'      => ['cluster' => 'HOME_TECH',         'title' => 'Su Terazisi',     'tier' => 'STANDARD', 'coins' => 10],
    'GOLDEN_WRENCH'     => ['cluster' => 'HOME_TECH',         'title' => 'Altın Anahtar',   'tier' => 'STANDARD', 'coins' => 50],
    'THERMAL_LENS'      => ['cluster' => 'HOME_TECH',         'title' => 'Termal Kamera',   'tier' => 'PRO',      'coins' => 200],
    'MASTER_TOOLBOX'    => ['cluster' => 'HOME_TECH',         'title' => 'Takım Sandığı',   'tier' => 'LEGEND',   'coins' => 500],
    // Oto & lojistik
    'SPARK_PLUG'        => ['cluster' => 'AUTO_LOGISTICS',    'title' => 'Buji',            'tier' => 'STANDARD', 'coins' => 10],
    'CERAMIC_ROTOR'     => ['cluster' => 'AUTO_LOGISTICS',    'title' => 'Seramik Disk',    'tier' => 'STANDARD', 'coins' => 100],
    'TWIN_TURBO'        => ['cluster' => 'AUTO_LOGISTICS',    'title' => 'Twin Turbo',      'tier' => 'PRO',      'coins' => 400],
    'GOLDEN_PISTON'     => ['cluster' => 'AUTO_LOGISTICS',    'title' => 'Altın Piston',    'tier' => 'LEGEND',   'coins' => 1000],
    // Etkinlik & medya
    'STAGE_MIC'         => ['cluster' => 'EVENTS_MEDIA',      'title' => 'Sahne Mikrofonu', 'tier' => 'STANDARD', 'coins' => 10],
    'CINEMA_CLAPPER'    => ['cluster' => 'EVENTS_MEDIA',      'title' => 'Sinema Klaketi',  'tier' => 'STANDARD', 'coins' => 100],
    'GIMBAL_8K'         => ['cluster' => 'EVENTS_MEDIA',      'title' => '8K Gimbal Lens',  'tier' => 'PRO',      'coins' => 350],
    'PRO_DRONE'         => ['cluster' => 'EVENTS_MEDIA',      'title' => '4K Pro Drone',    'tier' => 'LEGEND',   'coins' => 800],
    // Dijital & yapay zekâ
    'CODE_BRACKETS'     => ['cluster' => 'DIGITAL_AI',        'title' => 'Kod Parantezi',   'tier' => 'STANDARD', 'coins' => 10],
    'MECH_KEY'          => ['cluster' => 'DIGITAL_AI',        'title' => 'Mekanik Tuş',     'tier' => 'STANDARD', 'coins' => 80],
    'NEURAL_GPU'        => ['cluster' => 'DIGITAL_AI',        'title' => 'Nöral GPU Çipi',  'tier' => 'PRO',      'coins' => 300],
    'QUANTUM_RACK'      => ['cluster' => 'DIGITAL_AI',        'title' => 'Kuantum Kabin',   'tier' => 'LEGEND',   'coins' => 900],
    // Kişisel bakım & sağlıklı yaşam
    'STYLING_COMB'      => ['cluster' => 'PERSONAL_WELLNESS', 'title' => 'Şekil Tarağı',    'tier' => 'STANDARD', 'coins' => 10],
    'TITANIUM_SHEARS'   => ['cluster' => 'PERSONAL_WELLNESS', 'title' => 'Titanyum Makas',  'tier' => 'STANDARD', 'coins' => 80],
    'SAPPHIRE_ELIXIR'   => ['cluster' => 'PERSONAL_WELLNESS', 'title' => 'Safir Bakım',     'tier' => 'PRO',      'coins' => 250],
    'VIP_CROWN'         => ['cluster' => 'PERSONAL_WELLNESS', 'title' => 'Stil Tacı',       'tier' => 'LEGEND',   'coins' => 750],
    // Eğitim & danışmanlık
    'CHALK_STICK'       => ['cluster' => 'EDUCATION_CONSULT', 'title' => 'Tebeşir',         'tier' => 'STANDARD', 'coins' => 10],
    'ARCH_COMPASS'      => ['cluster' => 'EDUCATION_CONSULT', 'title' => 'Mimari Pergel',   'tier' => 'STANDARD', 'coins' => 80],
    'GOLD_FOUNTAIN_PEN' => ['cluster' => 'EDUCATION_CONSULT', 'title' => 'Dolma Kalem',     'tier' => 'PRO',      'coins' => 250],
    'MASTER_CHARTER'    => ['cluster' => 'EDUCATION_CONSULT', 'title' => 'Başusta Beratı',  'tier' => 'LEGEND',   'coins' => 700],
    // Sanat & yaratıcılık
    'PAINT_BRUSH'       => ['cluster' => 'ARTS_CREATIVE',     'title' => 'Fırça',           'tier' => 'STANDARD', 'coins' => 10],
    'GOLDEN_PALETTE'    => ['cluster' => 'ARTS_CREATIVE',     'title' => 'Altın Palet',     'tier' => 'STANDARD', 'coins' => 80],
    'VELVET_CURTAIN'    => ['cluster' => 'ARTS_CREATIVE',     'title' => 'Kadife Perde',    'tier' => 'PRO',      'coins' => 300],
    'LAUREL_CROWN'      => ['cluster' => 'ARTS_CREATIVE',     'title' => 'Defne Tacı',      'tier' => 'LEGEND',   'coins' => 800],
];

/** Gifts a viewer can send on a stream of $cluster (own + universal), cheapest first. */
function live_gifts_for_cluster(string $cluster): array
{
    $out = [];
    foreach (LIVE_GIFT_CATALOG as $code => $g) {
        if ($g['cluster'] === 'ALL' || $g['cluster'] === $cluster) {
            $out[] = ['code' => $code] + $g;
        }
    }
    usort($out, static fn(array $a, array $b): int => $a['coins'] <=> $b['coins']);
    return $out;
}

function live_gift_allowed_on(string $giftCode, string $streamCluster): bool
{
    $g = LIVE_GIFT_CATALOG[$giftCode] ?? null;
    return $g !== null && ($g['cluster'] === 'ALL' || $g['cluster'] === $streamCluster);
}

/**
 * Sending a gift must first debit the sender's jeton balance (bought through
 * App Store / Google Play in-app purchase). That wallet does not exist yet, so
 * sending is closed: otherwise a gift would credit the streamer with money no
 * one paid. Turn this on only together with the wallet debit.
 */
function live_gifts_sending_enabled(): bool
{
    return false;
}
