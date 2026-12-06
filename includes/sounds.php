<?php
declare(strict_types=1);

/**
 * Royalty-free Ustanomi studio sound catalog & `studio` effects validator
 * (PR-3: Camera Studio + "♪ Ses ekle" + PR-2 spinning vinyl soundTitle).
 */

const USTANOMI_LONG_VIDEO_MAX_BYTES       = 1_073_741_824; // 1024 MB (10 dk mode)
const USTANOMI_LONG_VIDEO_MAX_DURATION_MS = 600_000;       // 600 s (10 dk)
const USTANOMI_STUDIO_FILTERS             = ['warm', 'cool', 'mono', 'vivid', 'fade'];
const USTANOMI_STUDIO_MAX_TEXTS           = 10;
const USTANOMI_STUDIO_TEXT_MAX_CHARS      = 60;

/**
 * Royalty-free workshop & sector sound catalog (owned/synthesized ambient loops;
 * zero copyrighted commercial music).
 *
 * @return list<array{id:string,title:string,category:string,url:?string,durationSec:int}>
 */
function studio_sound_catalog(): array
{
    return [
        ['id' => 'atolye-tezgah',  'title' => 'Tezgâh ritmi',          'category' => 'Atölye', 'url' => null, 'durationSec' => 15],
        ['id' => 'atolye-matkap',  'title' => 'Matkap temposu',        'category' => 'Atölye', 'url' => null, 'durationSec' => 15],
        ['id' => 'atolye-kaynak',  'title' => 'Kaynak kıvılcımı',      'category' => 'Atölye', 'url' => null, 'durationSec' => 20],
        ['id' => 'atolye-zimpara', 'title' => 'Ahşap atölyesi',        'category' => 'Atölye', 'url' => null, 'durationSec' => 18],
        ['id' => 'sektor-mutfak',  'title' => 'Mutfak servisi',        'category' => 'Sektör', 'url' => null, 'durationSec' => 15],
        ['id' => 'sektor-klima',   'title' => 'Klima montajı',         'category' => 'Sektör', 'url' => null, 'durationSec' => 15],
        ['id' => 'sektor-tesisat', 'title' => 'Tesisat akışı',         'category' => 'Sektör', 'url' => null, 'durationSec' => 20],
        ['id' => 'sektor-oto',     'title' => 'Endüstriyel garaj 120', 'category' => 'Sektör', 'url' => null, 'durationSec' => 30],
    ];
}

/** Resolves human-readable sound title for a sound id (including client demo-* ids). */
function studio_sound_title(?string $soundId): ?string
{
    if ($soundId === null || $soundId === '') {
        return null;
    }
    static $demoAliases = [
        'demo-tezgah'  => 'Tezgâh ritmi',
        'demo-matkap'  => 'Matkap temposu',
        'demo-kaynak'  => 'Kaynak ışığı',
        'demo-mutfak'  => 'Mutfak servisi',
        'demo-klima'   => 'Klima montajı',
        'demo-tesisat' => 'Tesisat akışı',
    ];
    if (isset($demoAliases[$soundId])) {
        return $demoAliases[$soundId];
    }
    foreach (studio_sound_catalog() as $s) {
        if ($s['id'] === $soundId) {
            return $s['title'];
        }
    }
    return null;
}

/**
 * Validates and normalizes `studio` JSON metadata from `talent_video_upload.php`
 * or `talent_photo_upload.php`.
 *
 * @return array{studioJson:?string,soundId:?string}
 * @throws InvalidArgumentException when payload violates bounds
 */
function validate_studio_metadata(mixed $rawStudio, mixed $rawSoundId = null): array
{
    $soundId = null;
    if (is_string($rawSoundId) && trim($rawSoundId) !== '') {
        $cand = trim($rawSoundId);
        if (preg_match('/^[a-z0-9_-]{2,64}$/i', $cand) !== 1) {
            throw new InvalidArgumentException('Geçersiz ses kimliği.');
        }
        $soundId = $cand;
    }

    if ($rawStudio === null || $rawStudio === '') {
        $arr = $soundId !== null ? ['soundId' => $soundId] : [];
        return [
            'studioJson' => $arr === [] ? null : json_encode($arr, JSON_UNESCAPED_UNICODE),
            'soundId'    => $soundId,
        ];
    }

    $decoded = is_array($rawStudio) ? $rawStudio : json_decode((string)$rawStudio, true);
    if (!is_array($decoded)) {
        throw new InvalidArgumentException('Geçersiz stüdyo verisi.');
    }

    $clean = [];
    if (isset($decoded['filter']) && is_string($decoded['filter']) && $decoded['filter'] !== '' && $decoded['filter'] !== 'none') {
        if (!in_array($decoded['filter'], USTANOMI_STUDIO_FILTERS, true)) {
            throw new InvalidArgumentException('Geçersiz stüdyo filtresi.');
        }
        $clean['filter'] = $decoded['filter'];
    }

    if (isset($decoded['speed'])) {
        if (!is_numeric($decoded['speed'])) {
            throw new InvalidArgumentException('Geçersiz oynatma hızı.');
        }
        $speed = (float)$decoded['speed'];
        if ($speed < 0.25 || $speed > 4.0) {
            throw new InvalidArgumentException('Oynatma hızı 0.25x ile 4x arasında olmalıdır.');
        }
        if (abs($speed - 1.0) > 0.001) {
            $clean['speed'] = round($speed, 2);
        }
    }

    if (isset($decoded['texts'])) {
        if (!is_array($decoded['texts']) || count($decoded['texts']) > USTANOMI_STUDIO_MAX_TEXTS) {
            throw new InvalidArgumentException('En fazla ' . USTANOMI_STUDIO_MAX_TEXTS . ' metin etiketi eklenebilir.');
        }
        $texts = [];
        foreach ($decoded['texts'] as $item) {
            if (!is_array($item)) {
                throw new InvalidArgumentException('Geçersiz metin etiketi.');
            }
            $txt = trim(preg_replace('/[\x00-\x1F\x7F]/u', '', (string)($item['text'] ?? '')) ?? '');
            if ($txt === '') {
                continue;
            }
            if (mb_strlen($txt) > USTANOMI_STUDIO_TEXT_MAX_CHARS) {
                throw new InvalidArgumentException('Metin etiketi en fazla ' . USTANOMI_STUDIO_TEXT_MAX_CHARS . ' karakter olabilir.');
            }
            $txt = function_exists('mask_phone_numbers') ? mask_phone_numbers($txt) : $txt;
            $x = isset($item['x']) && is_numeric($item['x']) ? max(0.0, min(1.0, round((float)$item['x'], 4))) : 0.5;
            $y = isset($item['y']) && is_numeric($item['y']) ? max(0.0, min(1.0, round((float)$item['y'], 4))) : 0.4;
            $color = isset($item['color']) && is_numeric($item['color']) ? (int)$item['color'] : 0xFFFFFFFF;
            $texts[] = ['text' => $txt, 'x' => $x, 'y' => $y, 'color' => $color];
        }
        if ($texts !== []) {
            $clean['texts'] = $texts;
        }
    }

    if (isset($decoded['soundId']) && is_string($decoded['soundId']) && trim($decoded['soundId']) !== '') {
        $cand = trim($decoded['soundId']);
        if (preg_match('/^[a-z0-9_-]{2,64}$/i', $cand) !== 1) {
            throw new InvalidArgumentException('Geçersiz ses kimliği.');
        }
        $soundId = $cand;
    }
    if ($soundId !== null) {
        $clean['soundId'] = $soundId;
    }

    return [
        'studioJson' => $clean === [] ? null : (string)json_encode($clean, JSON_UNESCAPED_UNICODE),
        'soundId'    => $soundId,
    ];
}
