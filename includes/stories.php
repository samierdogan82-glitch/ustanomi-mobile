<?php
declare(strict_types=1);

/**
 * Stories helpers (api/stories.php). Pure functions, tested in
 * tests/php/stories_test.php.
 */

require_once __DIR__ . '/video-upload.php';

const USTANOMI_STORY_TTL_HOURS     = 24;
const USTANOMI_STORY_IMAGE_MS      = 5000;   // how long an image story is shown
const USTANOMI_STORY_VIDEO_MAX_MS  = 15000;  // stories are short clips
const USTANOMI_STORY_IMAGE_MAX_B   = 5_242_880;
const USTANOMI_STORY_CAPTION_MAX   = 200;
const USTANOMI_STORY_PER_DAY       = 30;

/** Public URL for a stored story file; only names we generate pass. */
function story_media_url(?string $storedFilename): ?string
{
    if ($storedFilename === null
        || preg_match('/^[a-f0-9]{32}\.(jpg|png|webp|mp4|mov|3gp)$/', $storedFilename) !== 1) {
        return null;
    }
    return uploads_public_base() . '/uploads/stories/' . $storedFilename;
}

/** Caption: single line, trimmed, capped. */
function normalize_story_caption(string $raw): string
{
    $s = preg_replace('/[\x00-\x1F\x7F]+/u', ' ', $raw) ?? '';
    $s = trim(preg_replace('/\s+/u', ' ', $s) ?? '');
    return mb_substr($s, 0, USTANOMI_STORY_CAPTION_MAX);
}

/** Expiry timestamp for a story created at $createdAt (UTC). */
function story_expires_at(DateTimeImmutable $createdAt): string
{
    return $createdAt->modify('+' . USTANOMI_STORY_TTL_HOURS . ' hours')->format('Y-m-d H:i:s');
}

/**
 * Groups flat story rows by pro and orders them for the stories bar:
 * the viewer's own stories first, then pros with unseen stories (newest
 * first), then fully seen ones.
 *
 * @param list<array{pro_user_id:int|string, handle:?string, full_name:string, is_verified_master:int|string,
 *                   id:int|string, media_type:string, media_url:?string, duration_ms:int|string,
 *                   caption:string, created_at:string, expires_at:string, seen:int|string}> $rows
 *         ordered by created_at ASC
 * @return list<array<string,mixed>>
 */
function story_groups(array $rows, int $viewerId): array
{
    $groups = [];
    foreach ($rows as $r) {
        $pro = (int)$r['pro_user_id'];
        if (!isset($groups[$pro])) {
            $groups[$pro] = [
                'proUserId'   => $pro,
                'handle'      => $r['handle'] !== null ? '@' . ltrim((string)$r['handle'], '@') : null,
                'displayName' => (string)$r['full_name'],
                'isVerified'  => (int)$r['is_verified_master'] === 1,
                'isMe'        => $pro === $viewerId,
                'hasUnseen'   => false,
                'latestAt'    => '',
                'stories'     => [],
            ];
        }
        $seen = (int)$r['seen'] === 1 || $pro === $viewerId;
        $groups[$pro]['stories'][] = [
            'id'         => (int)$r['id'],
            'mediaType'  => (string)$r['media_type'],
            'mediaUrl'   => $r['media_url'],
            'durationMs' => (int)$r['duration_ms'],
            'caption'    => (string)$r['caption'],
            'sticker'    => story_sticker_out(isset($r['sticker_json']) ? (string)$r['sticker_json'] : null),
            'createdAt'  => (string)$r['created_at'],
            'expiresAt'  => (string)$r['expires_at'],
            'seen'       => $seen,
        ];
        if (!$seen) {
            $groups[$pro]['hasUnseen'] = true;
        }
        if ((string)$r['created_at'] > $groups[$pro]['latestAt']) {
            $groups[$pro]['latestAt'] = (string)$r['created_at'];
        }
    }
    $list = array_values($groups);
    usort($list, static function (array $a, array $b): int {
        if ($a['isMe'] !== $b['isMe']) {
            return $a['isMe'] ? -1 : 1;
        }
        if ($a['hasUnseen'] !== $b['hasUnseen']) {
            return $a['hasUnseen'] ? -1 : 1;
        }
        return strcmp($b['latestAt'], $a['latestAt']);
    });
    return $list;
}

/** Sticker colours a story may use (text / background), as #RRGGBB. */
const USTANOMI_STORY_STICKER_COLORS = ['#FFFFFF', '#FFB020', '#FF5A5F', '#2EC4B6', '#111827'];
const USTANOMI_STORY_STICKER_TEXT_MAX   = 80;
const USTANOMI_STORY_POLL_OPTION_MAX    = 25;
const USTANOMI_STORY_ANSWER_MAX         = 200;

/** Trimmed one-line text without control characters, at most $max chars. */
function story_sticker_text(mixed $raw, int $max): string
{
    $s = preg_replace('/[\x00-\x1F\x7F]+/u', ' ', is_string($raw) ? $raw : '') ?? '';
    $s = trim(preg_replace('/\s+/u', ' ', $s) ?? '');
    if ($s === '') {
        throw new InvalidArgumentException('Çıkartma metni boş olamaz.');
    }
    if (mb_strlen($s) > $max) {
        throw new InvalidArgumentException("Çıkartma metni en fazla $max karakter olabilir.");
    }
    return $s;
}

/**
 * The client's sticker JSON -> the normalized array stored with the story,
 * or null for none. Throws InvalidArgumentException (Turkish message).
 *   TEXT:     {type, text, y, color}
 *   POLL:     {type, text (question), options: [a, b], y}
 *   QUESTION: {type, text (prompt), y}
 * y is the vertical position, 0.1 (top) .. 0.9 (bottom).
 */
function normalize_story_sticker(?string $json): ?array
{
    if ($json === null || trim($json) === '') {
        return null;
    }
    $in = json_decode($json, true);
    if (!is_array($in)) {
        throw new InvalidArgumentException('Geçersiz çıkartma.');
    }
    $type = is_string($in['type'] ?? null) ? $in['type'] : '';
    $y    = is_numeric($in['y'] ?? null) ? (float)$in['y'] : 0.7;
    $y    = round(max(0.1, min(0.9, $y)), 3);
    $text = story_sticker_text($in['text'] ?? '', USTANOMI_STORY_STICKER_TEXT_MAX);
    switch ($type) {
        case 'TEXT':
            $color = is_string($in['color'] ?? null) ? strtoupper($in['color']) : '#FFFFFF';
            if (!in_array($color, USTANOMI_STORY_STICKER_COLORS, true)) {
                $color = '#FFFFFF';
            }
            return ['type' => 'TEXT', 'text' => $text, 'y' => $y, 'color' => $color];
        case 'POLL':
            $opts = $in['options'] ?? null;
            if (!is_array($opts) || count($opts) !== 2) {
                throw new InvalidArgumentException('Ankette iki seçenek olmalı.');
            }
            $options = [
                story_sticker_text($opts[0] ?? '', USTANOMI_STORY_POLL_OPTION_MAX),
                story_sticker_text($opts[1] ?? '', USTANOMI_STORY_POLL_OPTION_MAX),
            ];
            return ['type' => 'POLL', 'text' => $text, 'options' => $options, 'y' => $y];
        case 'QUESTION':
            return ['type' => 'QUESTION', 'text' => $text, 'y' => $y];
        default:
            throw new InvalidArgumentException('Geçersiz çıkartma türü.');
    }
}

/** Stored sticker JSON -> array for the API (null when missing / broken). */
function story_sticker_out(?string $json): ?array
{
    if ($json === null || $json === '') {
        return null;
    }
    try {
        return normalize_story_sticker($json);
    } catch (InvalidArgumentException) {
        return null;
    }
}

/**
 * Poll totals per story from vote rows (story_id, option_index, user_id):
 * [storyId => ['counts' => [a, b], 'myVote' => ?int]].
 * @return array<int, array{counts: array{0:int,1:int}, myVote: ?int}>
 */
function story_poll_results(array $rows, int $viewer): array
{
    $out = [];
    foreach ($rows as $r) {
        $sid = (int)$r['story_id'];
        $opt = (int)$r['option_index'];
        $out[$sid] ??= ['counts' => [0, 0], 'myVote' => null];
        if ($opt === 0 || $opt === 1) {
            $out[$sid]['counts'][$opt]++;
            if ((int)$r['user_id'] === $viewer) {
                $out[$sid]['myVote'] = $opt;
            }
        }
    }
    return $out;
}
