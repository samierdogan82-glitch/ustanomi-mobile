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
 * @param list<array{author_user_id:int|string, handle:?string, full_name:string, is_verified_master:int|string,
 *                   id:int|string, media_type:string, media_url:?string, duration_ms:int|string,
 *                   caption:string, created_at:string, expires_at:string, seen:int|string}> $rows
 *         ordered by created_at ASC
 * @return list<array<string,mixed>>
 */
function story_groups(array $rows, int $viewerId): array
{
    $groups = [];
    foreach ($rows as $r) {
        $pro = (int)$r['author_user_id'];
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
            // Escaped like the create reply; the app decodes once.
            'caption'    => htmlspecialchars((string)$r['caption'], ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8'),
            // Who-saw-it count is the owner's business only.
            'viewCount'  => $pro === $viewerId ? (int)($r['view_count'] ?? 0) : null,
            'sticker'    => story_sticker_out(isset($r['sticker_json']) ? (string)$r['sticker_json'] : null),
            'closeFriends' => ($r['audience'] ?? 'PUBLIC') === 'CLOSE_FRIENDS',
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

/** Folder (under uploads/) of close-friends story media; never web-served. */
const USTANOMI_STORY_PRIVATE_DIR = 'stories_private';
const USTANOMI_CLOSE_FRIENDS_MAX = 500;

/** 'PUBLIC' / 'CLOSE_FRIENDS'; anything else is null (rejected). */
function story_audience(mixed $raw): ?string
{
    if ($raw === null) {
        return 'PUBLIC';
    }
    if (!is_string($raw)) {
        return null; // arrays / numbers are not an audience
    }
    $a = strtoupper(trim($raw));
    if ($a === '') {
        return 'PUBLIC';
    }
    return in_array($a, ['PUBLIC', 'CLOSE_FRIENDS'], true) ? $a : null;
}

/** Retry key of a publish (letters, digits, '-'); null when absent / bad. */
function story_client_request_id(mixed $raw): ?string
{
    return is_string($raw) && preg_match('/^[A-Za-z0-9-]{8,64}$/', $raw) === 1 ? $raw : null;
}

/**
 * Who may see story alias `$s`: everyone for PUBLIC; for CLOSE_FRIENDS the
 * owner, or a viewer who was on the list when it was posted AND still is.
 * Binds two distinct viewer placeholders (native prepares reject repeats).
 */
function story_access_sql(string $s, string $ownerParam, string $memberParam): string
{
    foreach ([$ownerParam, $memberParam] as $p) {
        if (preg_match('/^:[a-z0-9_]+$/', $p) !== 1) {
            throw new InvalidArgumentException('Invalid placeholder.');
        }
    }
    if (preg_match('/^[a-z_]+$/', $s) !== 1) {
        throw new InvalidArgumentException('Invalid alias.');
    }
    return "($s.audience = 'PUBLIC' OR $s.author_user_id = $ownerParam OR EXISTS (
        SELECT 1 FROM story_audience sa
        JOIN close_friends cf ON cf.owner_user_id = $s.author_user_id AND cf.friend_user_id = sa.user_id
        WHERE sa.story_id = $s.id AND sa.user_id = $memberParam))";
}

/** Media URL of a story: public file, or the access-checked endpoint. */
function story_media_url_for(int $storyId, string $audience, ?string $storedFilename): ?string
{
    if ($audience !== 'CLOSE_FRIENDS') {
        return story_media_url($storedFilename);
    }
    require_once __DIR__ . '/video-upload.php';
    return uploads_public_base() . '/api/story_media.php?id=' . $storyId;
}

/**
 * Byte range for a media response from a Range header, or null for the
 * whole file. Single "bytes=a-b" / "bytes=a-" / "bytes=-n" only.
 * @return array{0:int,1:int}|false|null  [start, end] inclusive; false = unsatisfiable
 */
function story_byte_range(?string $header, int $size): array|false|null
{
    if ($header === null || $header === '' || $size <= 0) {
        return null;
    }
    if (preg_match('/^bytes=(\d*)-(\d*)$/', trim($header), $m) !== 1 || ($m[1] === '' && $m[2] === '')) {
        return null;
    }
    if ($m[1] === '') {
        $n = (int)$m[2];
        return $n <= 0 ? false : [max(0, $size - $n), $size - 1];
    }
    $start = (int)$m[1];
    $end   = $m[2] === '' ? $size - 1 : min((int)$m[2], $size - 1);
    return $start > $end || $start >= $size ? false : [$start, $end];
}

const USTANOMI_HIGHLIGHTS_MAX       = 50;   // per profile
const USTANOMI_HIGHLIGHT_ITEMS_MAX  = 100;  // per highlight
const USTANOMI_HIGHLIGHT_TITLE_MAX  = 30;

/** Highlight name: one line, 1..30 chars; throws InvalidArgumentException. */
function normalize_highlight_title(mixed $raw): string
{
    $s = preg_replace('/[\x00-\x1F\x7F]+/u', ' ', is_string($raw) ? $raw : '') ?? '';
    $s = trim(preg_replace('/\s+/u', ' ', $s) ?? '');
    if ($s === '') {
        throw new InvalidArgumentException('Öne çıkan için bir ad yazın.');
    }
    if (mb_strlen($s) > USTANOMI_HIGHLIGHT_TITLE_MAX) {
        throw new InvalidArgumentException('Ad en fazla ' . USTANOMI_HIGHLIGHT_TITLE_MAX . ' karakter olabilir.');
    }
    return $s;
}

/** Positive int story ids, distinct, at most $max; throws on anything else. */
function highlight_story_ids(mixed $raw, int $max = USTANOMI_HIGHLIGHT_ITEMS_MAX): array
{
    if (!is_array($raw)) {
        throw new InvalidArgumentException('Geçersiz hikâye listesi.');
    }
    $out = [];
    foreach ($raw as $v) {
        $id = filter_var($v, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
        if ($id === false) {
            throw new InvalidArgumentException('Geçersiz hikâye listesi.');
        }
        $out[(int)$id] = true;
    }
    if (count($out) > $max) {
        throw new InvalidArgumentException("Bir öne çıkanda en fazla $max hikâye olabilir.");
    }
    return array_keys($out);
}

/**
 * What a viewer gets for one highlight, from the items they may see (each:
 * id, media_url, media_type), the chosen cover id and whether they own it.
 * Null = show nothing (a visitor with no visible item never learns it
 * exists). The cover falls back to the first visible item when the chosen
 * one is hidden from this viewer; the count is the visible count only.
 *
 * @param list<array{id:int, media_url:?string, media_type:string, audience?:string}> $visible
 * @return array{coverStoryId: ?int, coverUrl: ?string, coverIsVideo: bool, coverCloseFriends: bool, count: int}|null
 */
function highlight_view(array $visible, ?int $coverId, bool $isOwner): ?array
{
    if ($visible === [] && !$isOwner) {
        return null;
    }
    $cover = null;
    foreach ($visible as $v) {
        if ($coverId !== null && (int)$v['id'] === $coverId) {
            $cover = $v;
            break;
        }
    }
    $cover ??= $visible[0] ?? null;
    return [
        'coverStoryId' => $cover !== null ? (int)$cover['id'] : null,
        'coverUrl'     => $cover['media_url'] ?? null,
        'coverIsVideo' => ($cover['media_type'] ?? '') === 'VIDEO',
        // Close-friends cover: the app must send the session cookie.
        'coverCloseFriends' => ($cover['audience'] ?? 'PUBLIC') === 'CLOSE_FRIENDS',
        'count'        => count($visible),
    ];
}

/**
 * Stories of the given highlights that $viewer may see, grouped by highlight
 * id, oldest first. Same access rule as the feed; expiry does not apply (that
 * is what a highlight is for); deleted / hidden stories never come back.
 * @return array<int, list<array<string,mixed>>>
 */
function highlight_visible_items(PDO $pdo, array $highlightIds, int $viewer): array
{
    $highlightIds = array_values(array_unique(array_map('intval', $highlightIds)));
    if ($highlightIds === []) {
        return [];
    }
    $params = [':acc_owner' => $viewer, ':acc_member' => $viewer];
    $names  = [];
    foreach ($highlightIds as $i => $hid) {
        $names[] = ":h$i";
        $params[":h$i"] = $hid;
    }
    $q = $pdo->prepare('SELECT hi.highlight_id, s.id, s.author_user_id, s.media_type, s.media_filename, s.duration_ms,
               s.caption, s.sticker_json, s.audience, s.created_at, s.expires_at,
               u.full_name, u.is_verified_master, COALESCE(sp.handle, u.handle) AS handle, 1 AS seen
        FROM story_highlight_items hi
        JOIN story_highlights h ON h.id = hi.highlight_id
        JOIN pro_stories s ON s.id = hi.story_id AND s.author_user_id = h.owner_user_id AND s.moderation_state = "VISIBLE"
        JOIN users u ON u.id = s.author_user_id AND u.is_suspended = 0
        LEFT JOIN pro_social_profiles sp ON sp.user_id = s.author_user_id
        WHERE hi.highlight_id IN (' . implode(',', $names) . ') AND ' . story_access_sql('s', ':acc_owner', ':acc_member') . '
        ORDER BY s.created_at ASC, s.id ASC');
    $q->execute($params);
    $out = [];
    foreach ($q->fetchAll() as $r) {
        $r['media_url'] = story_media_url_for((int)$r['id'], (string)$r['audience'], (string)$r['media_filename']);
        unset($r['media_filename']);
        $out[(int)$r['highlight_id']][] = $r;
    }
    return $out;
}

/** My highlight $id, or null (also for someone else's: uniform 404). */
function own_highlight(PDO $pdo, int $id, int $uid): ?array
{
    $q = $pdo->prepare('SELECT id, owner_user_id, title, cover_story_id FROM story_highlights WHERE id = :id AND owner_user_id = :u');
    $q->execute([':id' => $id, ':u' => $uid]);
    return $q->fetch() ?: null;
}

/** The subset of $ids that are my own, not deleted stories (any age). */
function own_story_ids(PDO $pdo, array $ids, int $uid): array
{
    if ($ids === []) {
        return [];
    }
    $params = [':u' => $uid];
    $names  = [];
    foreach (array_values($ids) as $i => $id) {
        $names[] = ":s$i";
        $params[":s$i"] = (int)$id;
    }
    $q = $pdo->prepare('SELECT id FROM pro_stories WHERE author_user_id = :u AND moderation_state = "VISIBLE" AND id IN (' . implode(',', $names) . ')');
    $q->execute($params);
    return array_map('intval', $q->fetchAll(PDO::FETCH_COLUMN));
}
