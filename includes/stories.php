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
