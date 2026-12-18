<?php
declare(strict_types=1);

/**
 * Stories: 24-hour photo/video posts by pros.
 *
 * GET  ?action=feed                     -> active stories grouped by pro, with seen state
 * GET  ?action=pro&proUserId=N          -> one pro's active stories
 * POST multipart {action: create, media (file), caption, durationMs}   pros only
 * POST JSON {action: view, storyId}     -> mark seen (auth)
 * POST JSON {action: delete, storyId}   -> own story only
 * POST JSON {action: vote, storyId, option: 0|1}   -> poll sticker, once
 * POST JSON {action: answer, storyId, body}        -> question sticker
 * GET  ?action=answers&storyId=N        -> question answers, owner only
 * GET  ?action=viewers&storyId=N        -> who saw it (owner only, newest first)
 * create also takes `sticker` (JSON, see normalize_story_sticker),
 * `audience` (PUBLIC | CLOSE_FRIENDS) and `clientRequestId` (retry key).
 * GET  ?action=close_friends            -> my list (owner only)
 * POST JSON {action: close_friend, userId, on}     -> add / remove
 * Story media is served only by api/story_media.php.
 * Highlights (collections kept past 24 hours):
 * GET  ?action=highlights&userId=N      -> that profile's highlights I may see
 * GET  ?action=highlight&id=N           -> its stories I may see (404 if none)
 * GET  ?action=archive                  -> my own stories, expired too
 * POST JSON highlight_create {title, storyIds[], coverStoryId?, clientRequestId?}
 *           highlight_update {id, title?, coverStoryId?}
 *           highlight_items  {id, add[], remove[]}
 *           highlight_delete {id}        -> owner only (uniform 404)
 */

require_once __DIR__ . '/../includes/media-quarantine.php';
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/stories.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/notifications.php';
init_secure_session();

$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$pdo    = db();
$viewer = (int)($_SESSION['user_id'] ?? 0);

const STORY_FEED_SQL = 'SELECT s.id, s.author_user_id, s.media_type, s.media_filename, s.duration_ms, s.caption, s.sticker_json, s.audience,
            s.created_at, s.expires_at, u.full_name, u.is_verified_master, COALESCE(sp.handle, u.handle) AS handle,
            CASE WHEN v.story_id IS NULL THEN 0 ELSE 1 END AS seen,
            (SELECT COUNT(*) FROM story_views vc WHERE vc.story_id = s.id) AS view_count
     FROM pro_stories s
     JOIN users u ON u.id = s.author_user_id AND u.is_suspended = 0
     LEFT JOIN pro_social_profiles sp ON sp.user_id = s.author_user_id
     LEFT JOIN story_views v ON v.story_id = s.id AND v.viewer_user_id = :viewer
     WHERE s.moderation_state = "VISIBLE" AND s.expires_at > UTC_TIMESTAMP()';

/** Replies with the story already made for this retry key, if any. */
function story_return_existing(PDO $pdo, int $uid, string $requestId): void
{
    $dupe = $pdo->prepare('SELECT id, media_type, media_filename, duration_ms, caption, sticker_json, audience, created_at, expires_at
         FROM pro_stories WHERE author_user_id = :u AND client_request_id = :r');
    $dupe->execute([':u' => $uid, ':r' => $requestId]);
    $d = $dupe->fetch();
    if (!$d) {
        return;
    }
    json_response(['status' => 'ok', 'duplicate' => true, 'story' => [
        'id'           => (int)$d['id'],
        'mediaType'    => (string)$d['media_type'],
        'mediaUrl'     => story_media_url_for((int)$d['id'], (string)$d['audience'], (string)$d['media_filename']),
        'durationMs'   => (int)$d['duration_ms'],
        'caption'      => e((string)$d['caption']),
        'sticker'      => story_sticker_out($d['sticker_json'] !== null ? (string)$d['sticker_json'] : null),
        'closeFriends' => $d['audience'] === 'CLOSE_FRIENDS',
        'createdAt'    => (string)$d['created_at'],
        'expiresAt'    => (string)$d['expires_at'],
        'seen'         => true,
    ]]);
}

/**
 * Whose stories reach the home strip (binds :strip_me / :strip_follower).
 * A pro's stories are a shop window and go to everyone; an account that is
 * not a pro reaches only its own followers (and itself). A profile still
 * shows its owner's stories to any visitor (action=pro).
 */
function story_strip_scope(): string
{
    return " AND (u.role IN ('MASTER', 'ADMIN') OR s.author_user_id = :strip_me
        OR EXISTS (SELECT 1 FROM pro_follows sf WHERE sf.follower_user_id = :strip_follower AND sf.target_user_id = s.author_user_id))";
}

/** Access clause for the feed queries (binds :acc_owner / :acc_member). */
function story_feed_access(): string
{
    return ' AND ' . story_access_sql('s', ':acc_owner', ':acc_member');
}

/**
 * Poll totals (and my vote) on POLL stickers; answer counts on my own
 * QUESTION stickers. Two queries for the whole feed.
 */
function story_with_interactions(PDO $pdo, array $groups, int $viewer): array
{
    $polls = [];
    $mineQ = [];
    foreach ($groups as $g) {
        foreach ($g['stories'] as $s) {
            $type = $s['sticker']['type'] ?? null;
            if ($type === 'POLL') {
                $polls[] = (int)$s['id'];
            } elseif ($type === 'QUESTION' && $g['isMe']) {
                $mineQ[] = (int)$s['id'];
            }
        }
    }
    $results = [];
    if ($polls !== []) {
        $in = implode(',', array_fill(0, count($polls), '?'));
        $q  = $pdo->prepare("SELECT story_id, option_index, user_id FROM story_poll_votes WHERE story_id IN ($in)");
        $q->execute($polls);
        $results = story_poll_results($q->fetchAll(), $viewer);
    }
    $answers = [];
    if ($mineQ !== []) {
        $in = implode(',', array_fill(0, count($mineQ), '?'));
        $q  = $pdo->prepare("SELECT story_id, COUNT(*) AS c FROM story_question_answers WHERE story_id IN ($in) GROUP BY story_id");
        $q->execute($mineQ);
        $answers = array_column($q->fetchAll(), 'c', 'story_id');
    }
    foreach ($groups as &$g) {
        foreach ($g['stories'] as &$s) {
            $type = $s['sticker']['type'] ?? null;
            if ($type === 'POLL') {
                $s['poll'] = $results[(int)$s['id']] ?? ['counts' => [0, 0], 'myVote' => null];
            } elseif ($type === 'QUESTION' && $g['isMe']) {
                $s['answerCount'] = (int)($answers[(int)$s['id']] ?? 0);
            }
        }
        unset($s);
    }
    unset($g);
    return $groups;
}

/** A visible, unexpired story $viewer may see, with a sticker of $type. */
function story_with_sticker(PDO $pdo, int $storyId, string $type, int $viewer): ?array
{
    $q = $pdo->prepare('SELECT s.id, s.author_user_id, s.sticker_json FROM pro_stories s
         WHERE s.id = :id AND s.moderation_state = "VISIBLE" AND s.expires_at > UTC_TIMESTAMP()
           AND ' . story_access_sql('s', ':acc_owner', ':acc_member'));
    $q->execute([':id' => $storyId, ':acc_owner' => $viewer, ':acc_member' => $viewer]);
    $row = $q->fetch();
    if (!$row || (story_sticker_out((string)($row['sticker_json'] ?? ''))['type'] ?? null) !== $type) {
        return null;
    }
    return $row;
}

function story_rows_with_urls(array $rows): array
{
    foreach ($rows as &$r) {
        $r['media_url'] = story_media_url_for((int)$r['id'], (string)($r['audience'] ?? 'PUBLIC'), (string)$r['media_filename']);
        unset($r['media_filename']);
    }
    return $rows;
}

if ($method === 'GET') {
    $action = (string)($_GET['action'] ?? 'feed');
    // Signed-in viewers never see stories of pros they blocked or who blocked them.
    $blockSql    = $viewer > 0 ? ' AND ' . blocked_filter_sql('s.author_user_id', ':me') : '';
    $blockParams = $viewer > 0 ? [':me' => $viewer] : [];

    if ($action === 'feed') {
        // Newest 500 (an older cut would hide the latest stories), handed to
        // story_groups() oldest first as it expects.
        $stmt = $pdo->prepare(STORY_FEED_SQL . story_feed_access() . story_strip_scope() . $blockSql . ' ORDER BY s.created_at DESC, s.id DESC LIMIT 500');
        $stmt->execute([':viewer' => $viewer, ':acc_owner' => $viewer, ':acc_member' => $viewer,
            ':strip_me' => $viewer, ':strip_follower' => $viewer] + $blockParams);
        $groups = story_groups(story_rows_with_urls(array_reverse($stmt->fetchAll())), $viewer);
        json_response(['status' => 'ok', 'groups' => story_with_interactions($pdo, $groups, $viewer)]);
    }

    if ($action === 'pro') {
        $proId = filter_var($_GET['proUserId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
        if ($proId === false || $proId === null) {
            json_response(['status' => 'error', 'message' => 'Geçersiz uzman.'], 400);
        }
        $stmt = $pdo->prepare(STORY_FEED_SQL . story_feed_access() . $blockSql . ' AND s.author_user_id = :pro ORDER BY s.created_at ASC LIMIT 50');
        $stmt->execute([':viewer' => $viewer, ':pro' => (int)$proId, ':acc_owner' => $viewer, ':acc_member' => $viewer] + $blockParams);
        $groups = story_with_interactions($pdo, story_groups(story_rows_with_urls($stmt->fetchAll()), $viewer), $viewer);
        json_response(['status' => 'ok', 'group' => $groups[0] ?? null]);
    }

    if ($action === 'close_friends') {
        // My own list only; nobody else's is ever returned.
        if ($viewer <= 0) {
            json_response(['status' => 'error', 'message' => 'Giriş yapmalısınız.'], 401);
        }
        $q = $pdo->prepare('SELECT cf.friend_user_id, u.full_name, COALESCE(sp.handle, u.handle) AS handle
             FROM close_friends cf JOIN users u ON u.id = cf.friend_user_id AND u.is_active = 1 AND u.is_suspended = 0
             LEFT JOIN pro_social_profiles sp ON sp.user_id = cf.friend_user_id
             WHERE cf.owner_user_id = :me AND ' . blocked_filter_sql('cf.friend_user_id', ':b') . '
             ORDER BY u.full_name LIMIT ' . USTANOMI_CLOSE_FRIENDS_MAX);
        $q->execute([':me' => $viewer, ':b' => $viewer]);
        json_response(['status' => 'ok', 'people' => array_map(static fn(array $r): array => [
            'userId'      => (int)$r['friend_user_id'],
            'displayName' => e((string)$r['full_name']),
            'handle'      => $r['handle'] !== null ? '@' . e((string)$r['handle']) : null,
        ], $q->fetchAll())]);
    }

    if ($action === 'highlights') {
        $owner = (int)($_GET['userId'] ?? 0);
        // A block either way: the visitor sees no highlights at all.
        if ($owner <= 0 || ($viewer > 0 && $viewer !== $owner && is_blocked_between($pdo, $viewer, $owner))) {
            json_response(['status' => 'ok', 'highlights' => []]);
        }
        $h = $pdo->prepare('SELECT id, title, cover_story_id FROM story_highlights WHERE owner_user_id = :o ORDER BY id ASC LIMIT ' . USTANOMI_HIGHLIGHTS_MAX);
        $h->execute([':o' => $owner]);
        $rows  = $h->fetchAll();
        $items = highlight_visible_items($pdo, array_column($rows, 'id'), $viewer);
        $out   = [];
        foreach ($rows as $r) {
            $view = highlight_view($items[(int)$r['id']] ?? [], $r['cover_story_id'] !== null ? (int)$r['cover_story_id'] : null, $viewer === $owner);
            if ($view !== null) {
                $out[] = ['id' => (int)$r['id'], 'title' => (string)$r['title']] + $view;
            }
        }
        json_response(['status' => 'ok', 'highlights' => $out]);
    }

    if ($action === 'highlight') {
        $id = (int)($_GET['id'] ?? 0);
        $h  = $pdo->prepare('SELECT id, owner_user_id, title FROM story_highlights WHERE id = :id');
        $h->execute([':id' => $id]);
        $hl = $h->fetch();
        $items = $hl ? (highlight_visible_items($pdo, [$id], $viewer)[$id] ?? []) : [];
        // Same 404 for missing, blocked and "nothing you may see".
        if (!$hl || $items === [] || ($viewer > 0 && $viewer !== (int)$hl['owner_user_id']
                && is_blocked_between($pdo, $viewer, (int)$hl['owner_user_id']))) {
            json_response(['status' => 'error', 'message' => 'Öne çıkan bulunamadı.'], 404);
        }
        $groups = story_with_interactions($pdo, story_groups($items, $viewer), $viewer);
        json_response(['status' => 'ok', 'highlight' => ['id' => (int)$hl['id'], 'title' => (string)$hl['title']], 'group' => $groups[0] ?? null]);
    }

    if ($action === 'archive') {
        if ($viewer <= 0) {
            json_response(['status' => 'error', 'message' => 'Giriş yapmalısınız.'], 401);
        }
        // My own stories, expired ones too: the source for highlights.
        $q = $pdo->prepare('SELECT id, media_type, media_filename, audience, created_at, expires_at,
                   CASE WHEN expires_at > UTC_TIMESTAMP() THEN 0 ELSE 1 END AS expired
             FROM pro_stories WHERE author_user_id = :u AND moderation_state = "VISIBLE"
             ORDER BY id DESC LIMIT 200');
        $q->execute([':u' => $viewer]);
        json_response(['status' => 'ok', 'stories' => array_map(static fn(array $r): array => [
            'id'           => (int)$r['id'],
            'mediaType'    => (string)$r['media_type'],
            'mediaUrl'     => story_media_url_for((int)$r['id'], (string)$r['audience'], (string)$r['media_filename']),
            'closeFriends' => $r['audience'] === 'CLOSE_FRIENDS',
            'createdAt'    => (string)$r['created_at'],
            'expired'      => (int)$r['expired'] === 1,
        ], $q->fetchAll())]);
    }

    if ($action === 'viewers') {
        // Owner only; same 404 for "missing" and "not your story". Expired
        // stories still list their viewers (archive).
        $storyId = (int)($_GET['storyId'] ?? 0);
        $q = $pdo->prepare('SELECT 1 FROM pro_stories WHERE id = :id AND author_user_id = :u AND moderation_state = "VISIBLE"');
        $q->execute([':id' => $storyId, ':u' => $viewer]);
        if ($viewer <= 0 || !$q->fetchColumn()) {
            json_response(['status' => 'error', 'message' => 'Hikâye bulunamadı.'], 404);
        }
        $v = $pdo->prepare('SELECT v.viewer_user_id, v.viewed_at, u.full_name, COALESCE(sp.handle, u.handle) AS handle
             FROM story_views v JOIN users u ON u.id = v.viewer_user_id AND u.is_suspended = 0
             LEFT JOIN pro_social_profiles sp ON sp.user_id = v.viewer_user_id
             WHERE v.story_id = :id AND ' . blocked_filter_sql('v.viewer_user_id', ':me') . '
             ORDER BY v.viewed_at DESC, v.viewer_user_id DESC LIMIT 200');
        $v->execute([':id' => $storyId, ':me' => $viewer]);
        $c = $pdo->prepare('SELECT COUNT(*) FROM story_views WHERE story_id = :id');
        $c->execute([':id' => $storyId]);
        json_response(['status' => 'ok', 'count' => (int)$c->fetchColumn(), 'viewers' => array_map(static fn(array $r): array => [
            'userId'      => (int)$r['viewer_user_id'],
            'displayName' => e((string)$r['full_name']),
            'handle'      => $r['handle'] !== null ? '@' . e((string)$r['handle']) : null,
            'viewedAt'    => (string)$r['viewed_at'],
        ], $v->fetchAll())]);
    }

    if ($action === 'answers') {
        // Owner only; same 404 for "missing" and "not your story".
        $storyId = (int)($_GET['storyId'] ?? 0);
        $q = $pdo->prepare('SELECT 1 FROM pro_stories WHERE id = :id AND author_user_id = :u AND moderation_state = "VISIBLE"');
        $q->execute([':id' => $storyId, ':u' => $viewer]);
        if ($viewer <= 0 || !$q->fetchColumn()) {
            json_response(['status' => 'error', 'message' => 'Hikâye bulunamadı.'], 404);
        }
        $a = $pdo->prepare('SELECT a.id, a.body, a.created_at, u.full_name, COALESCE(sp.handle, u.handle) AS handle
             FROM story_question_answers a JOIN users u ON u.id = a.user_id AND u.is_suspended = 0
             LEFT JOIN pro_social_profiles sp ON sp.user_id = a.user_id
             WHERE a.story_id = :id AND ' . blocked_filter_sql('a.user_id', ':me') . '
             ORDER BY a.id DESC LIMIT 200');
        $a->execute([':id' => $storyId, ':me' => $viewer]);
        $answers = array_map(static fn(array $r): array => [
            'id'         => (int)$r['id'],
            'body'       => e((string)$r['body']),
            'authorName' => e((string)$r['full_name']),
            'handle'     => $r['handle'] !== null ? '@' . e((string)$r['handle']) : null,
            'createdAt'  => (string)$r['created_at'],
        ], $a->fetchAll());
        json_response(['status' => 'ok', 'answers' => $answers]);
    }

    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

// Multipart create vs JSON actions.
$isMultipart = str_starts_with((string)($_SERVER['CONTENT_TYPE'] ?? ''), 'multipart/form-data');
$payload     = $isMultipart ? $_POST : read_json_body();
require_valid_csrf($payload);
enforce_honeypot_trap($payload);
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$uid    = (int)$user['id'];
$action = (string)($payload['action'] ?? ($isMultipart ? 'create' : ''));

if ($action === 'close_friend') {
    enforce_waf_rate_limit('close_friend', 120, 60);
    $target = filter_var($payload['userId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    $on     = filter_var($payload['on'] ?? true, FILTER_VALIDATE_BOOLEAN);
    if ($target === false || $target === null || (int)$target === $uid) {
        json_response(['status' => 'error', 'message' => 'Geçersiz kullanıcı.'], 400);
    }
    if (!$on) {
        $pdo->prepare('DELETE FROM close_friends WHERE owner_user_id = :me AND friend_user_id = :t')
            ->execute([':me' => $uid, ':t' => (int)$target]);
        json_response(['status' => 'ok', 'userId' => (int)$target, 'on' => false]);
    }
    $t = $pdo->prepare('SELECT 1 FROM users WHERE id = :t AND is_active = 1 AND is_suspended = 0');
    $t->execute([':t' => (int)$target]);
    if (!$t->fetchColumn() || is_blocked_between($pdo, $uid, (int)$target)) {
        json_response(['status' => 'error', 'message' => 'Kullanıcı bulunamadı.'], 404);
    }
    $n = $pdo->prepare('SELECT COUNT(*) FROM close_friends WHERE owner_user_id = :me');
    $n->execute([':me' => $uid]);
    if ((int)$n->fetchColumn() >= USTANOMI_CLOSE_FRIENDS_MAX) {
        json_response(['status' => 'error', 'message' => 'Yakın arkadaş listesi dolu.'], 409);
    }
    $pdo->prepare('INSERT IGNORE INTO close_friends (owner_user_id, friend_user_id) VALUES (:me, :t)')
        ->execute([':me' => $uid, ':t' => (int)$target]);
    json_response(['status' => 'ok', 'userId' => (int)$target, 'on' => true]);
}

if (str_starts_with($action, 'highlight_')) {
    enforce_waf_rate_limit('story_highlight', 60, 60);
    try {
        if ($action === 'highlight_create') {
            $title = normalize_highlight_title($payload['title'] ?? '');
            $ids   = highlight_story_ids($payload['storyIds'] ?? []);
            if ($ids === []) {
                throw new InvalidArgumentException('En az bir hikâye seçin.');
            }
            // A retry with the same key gets the first highlight, not a copy.
            $requestId = story_client_request_id($payload['clientRequestId'] ?? null);
            $again = static function () use ($pdo, $uid, $requestId): ?int {
                if ($requestId === null) {
                    return null;
                }
                $q = $pdo->prepare('SELECT id FROM story_highlights WHERE owner_user_id = :u AND client_request_id = :r');
                $q->execute([':u' => $uid, ':r' => $requestId]);
                $id = $q->fetchColumn();
                return $id === false ? null : (int)$id;
            };
            if (($prev = $again()) !== null) {
                json_response(['status' => 'ok', 'id' => $prev]);
            }
            $own = own_story_ids($pdo, $ids, $uid);
            if (count($own) !== count($ids)) {
                json_response(['status' => 'error', 'message' => 'Hikâye bulunamadı.'], 404);
            }
            $n = $pdo->prepare('SELECT COUNT(*) FROM story_highlights WHERE owner_user_id = :u');
            $n->execute([':u' => $uid]);
            if ((int)$n->fetchColumn() >= USTANOMI_HIGHLIGHTS_MAX) {
                json_response(['status' => 'error', 'message' => 'En fazla ' . USTANOMI_HIGHLIGHTS_MAX . ' öne çıkan olabilir.'], 409);
            }
            $cover = (int)($payload['coverStoryId'] ?? 0);
            $cover = in_array($cover, $own, true) ? $cover : $own[0];
            $pdo->beginTransaction();
            try {
                $pdo->prepare('INSERT INTO story_highlights (owner_user_id, title, cover_story_id, client_request_id) VALUES (:u, :t, :c, :r)')
                    ->execute([':u' => $uid, ':t' => $title, ':c' => $cover, ':r' => $requestId]);
            } catch (PDOException $dup) {
                // Two copies of the same request raced: the other one won.
                $pdo->rollBack();
                if ($dup->getCode() === '23000' && ($prev = $again()) !== null) {
                    json_response(['status' => 'ok', 'id' => $prev]);
                }
                throw $dup;
            }
            $hid = (int)$pdo->lastInsertId();
            $ins = $pdo->prepare('INSERT IGNORE INTO story_highlight_items (highlight_id, story_id) VALUES (:h, :s)');
            foreach ($own as $sid) {
                $ins->execute([':h' => $hid, ':s' => $sid]);
            }
            $pdo->commit();
            json_response(['status' => 'ok', 'id' => $hid], 201);
        }

        $hl = own_highlight($pdo, (int)($payload['id'] ?? 0), $uid);
        if ($hl === null) {
            json_response(['status' => 'error', 'message' => 'Öne çıkan bulunamadı.'], 404);
        }
        $hid = (int)$hl['id'];

        if ($action === 'highlight_update') {
            $title = array_key_exists('title', $payload) ? normalize_highlight_title($payload['title']) : (string)$hl['title'];
            $cover = $hl['cover_story_id'] !== null ? (int)$hl['cover_story_id'] : null;
            if (array_key_exists('coverStoryId', $payload)) {
                $c = $pdo->prepare('SELECT 1 FROM story_highlight_items WHERE highlight_id = :h AND story_id = :s');
                $c->execute([':h' => $hid, ':s' => (int)$payload['coverStoryId']]);
                if (!$c->fetchColumn()) {
                    throw new InvalidArgumentException('Kapak bu öne çıkandaki bir hikâye olmalı.');
                }
                $cover = (int)$payload['coverStoryId'];
            }
            $pdo->prepare('UPDATE story_highlights SET title = :t, cover_story_id = :c WHERE id = :h AND owner_user_id = :u')
                ->execute([':t' => $title, ':c' => $cover, ':h' => $hid, ':u' => $uid]);
            json_response(['status' => 'ok', 'id' => $hid]);
        }

        if ($action === 'highlight_items') {
            $add    = own_story_ids($pdo, highlight_story_ids($payload['add'] ?? []), $uid);
            $remove = highlight_story_ids($payload['remove'] ?? []);
            $pdo->beginTransaction();
            $ins = $pdo->prepare('INSERT IGNORE INTO story_highlight_items (highlight_id, story_id) VALUES (:h, :s)');
            foreach ($add as $sid) {
                $ins->execute([':h' => $hid, ':s' => $sid]);
            }
            // Only this highlight's link goes; the story and its other
            // highlights are untouched.
            $del = $pdo->prepare('DELETE FROM story_highlight_items WHERE highlight_id = :h AND story_id = :s');
            foreach ($remove as $sid) {
                $del->execute([':h' => $hid, ':s' => $sid]);
            }
            $cnt = $pdo->prepare('SELECT COUNT(*) FROM story_highlight_items WHERE highlight_id = :h');
            $cnt->execute([':h' => $hid]);
            if ((int)$cnt->fetchColumn() > USTANOMI_HIGHLIGHT_ITEMS_MAX) {
                $pdo->rollBack();
                throw new InvalidArgumentException('Bir öne çıkanda en fazla ' . USTANOMI_HIGHLIGHT_ITEMS_MAX . ' hikâye olabilir.');
            }
            // A removed cover falls back to the first remaining story.
            $pdo->prepare('UPDATE story_highlights h SET cover_story_id = (
                    SELECT MIN(story_id) FROM story_highlight_items WHERE highlight_id = h.id)
                 WHERE h.id = :h AND (h.cover_story_id IS NULL OR NOT EXISTS (
                    SELECT 1 FROM story_highlight_items i WHERE i.highlight_id = h.id AND i.story_id = h.cover_story_id))')
                ->execute([':h' => $hid]);
            $pdo->commit();
            json_response(['status' => 'ok', 'id' => $hid]);
        }

        if ($action === 'highlight_delete') {
            // The stories stay; only the collection and its links go.
            $pdo->prepare('DELETE FROM story_highlights WHERE id = :h AND owner_user_id = :u')
                ->execute([':h' => $hid, ':u' => $uid]);
            json_response(['status' => 'ok', 'id' => $hid]);
        }
    } catch (InvalidArgumentException $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
    }
    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

if ($action === 'view') {
    enforce_waf_rate_limit('story_view', 600, 600);
    $storyId = filter_var($payload['storyId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    if ($storyId === false || $storyId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz hikâye.'], 400);
    }
    // INSERT ... SELECT: only visible, unexpired stories this viewer may see.
    $pdo->prepare(
        'INSERT IGNORE INTO story_views (story_id, viewer_user_id)
         SELECT s.id, :u FROM pro_stories s WHERE s.id = :id AND s.moderation_state = "VISIBLE"
           AND s.expires_at > UTC_TIMESTAMP() AND ' . story_access_sql('s', ':acc_owner', ':acc_member')
    )->execute([':u' => $uid, ':id' => (int)$storyId, ':acc_owner' => $uid, ':acc_member' => $uid]);
    json_response(['status' => 'ok']);
}

if ($action === 'vote') {
    enforce_waf_rate_limit('story_vote', 60, 60);
    $storyId = (int)($payload['storyId'] ?? 0);
    $option  = filter_var($payload['option'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 0, 'max_range' => 1]]);
    $story   = story_with_sticker($pdo, $storyId, 'POLL', $uid);
    if ($story === null || is_blocked_between($pdo, $uid, (int)$story['author_user_id'])) {
        json_response(['status' => 'error', 'message' => 'Anket bulunamadı.'], 404);
    }
    if ($option === false || $option === null || (int)$story['author_user_id'] === $uid) {
        json_response(['status' => 'error', 'message' => 'Geçersiz oy.'], 400);
    }
    // One vote per person; a second one is ignored, not changed.
    $pdo->prepare('INSERT IGNORE INTO story_poll_votes (story_id, user_id, option_index) VALUES (:s, :u, :o)')
        ->execute([':s' => $storyId, ':u' => $uid, ':o' => (int)$option]);
    $q = $pdo->prepare('SELECT story_id, option_index, user_id FROM story_poll_votes WHERE story_id = :s');
    $q->execute([':s' => $storyId]);
    json_response(['status' => 'ok', 'poll' => story_poll_results($q->fetchAll(), $uid)[$storyId] ?? ['counts' => [0, 0], 'myVote' => null]]);
}

if ($action === 'answer') {
    enforce_waf_rate_limit('story_answer', 20, 600);
    $storyId = (int)($payload['storyId'] ?? 0);
    $story   = story_with_sticker($pdo, $storyId, 'QUESTION', $uid);
    if ($story === null || is_blocked_between($pdo, $uid, (int)$story['author_user_id'])) {
        json_response(['status' => 'error', 'message' => 'Soru bulunamadı.'], 404);
    }
    if ((int)$story['author_user_id'] === $uid) {
        json_response(['status' => 'error', 'message' => 'Kendi sorunu yanıtlayamazsın.'], 400);
    }
    try {
        $body = story_sticker_text($payload['body'] ?? '', USTANOMI_STORY_ANSWER_MAX);
    } catch (InvalidArgumentException $ex) {
        json_response(['status' => 'error', 'message' => 'Yanıt 1-' . USTANOMI_STORY_ANSWER_MAX . ' karakter olmalı.'], 400);
    }
    $pdo->prepare('INSERT INTO story_question_answers (story_id, user_id, body) VALUES (:s, :u, :b)')
        ->execute([':s' => $storyId, ':u' => $uid, ':b' => $body]);
    notify_user($pdo, (int)$story['author_user_id'], 'NEW_COMMENT',
        ($user['full_name'] ?? 'Bir kullanıcı') . ' hikâyendeki soruyu yanıtladı', mb_substr($body, 0, 120));
    json_response(['status' => 'ok'], 201);
}

if ($action === 'delete') {
    enforce_waf_rate_limit('story_delete', 60, 600);
    $storyId = filter_var($payload['storyId'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
    $upd = $pdo->prepare(
        'UPDATE pro_stories SET moderation_state = "DELETED"
         WHERE id = :id AND author_user_id = :u AND moderation_state = "VISIBLE"'
    );
    $upd->execute([':id' => (int)$storyId, ':u' => $uid]);
    // Same answer for missing and not-yours: ids of other users' stories stay private.
    if ($upd->rowCount() !== 1) {
        json_response(['status' => 'error', 'message' => 'Hikâye bulunamadı.'], 404);
    }
    quarantine_uploads(array_filter([story_media_path($pdo, (int)$storyId)]));
    log_security_audit('STORY_DELETED', 'STORY', (string)$storyId);
    json_response(['status' => 'ok']);
}

if ($action !== 'create') {
    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

// Every account may publish a story; who gets it in the strip is decided
// by story_strip_scope() when the feed is read.
// Retry / double tap: the same request id returns the story already made,
// before the daily limit counts it as a new attempt.
$requestId = story_client_request_id($payload['clientRequestId'] ?? null);
if ($requestId !== null) {
    story_return_existing($pdo, $uid, $requestId);
}
enforce_waf_rate_limit('story_create', USTANOMI_STORY_PER_DAY, 86400);

if (empty($_FILES['media']) || !is_array($_FILES['media']) || is_array($_FILES['media']['name'] ?? null)) {
    json_response(['status' => 'error', 'message' => 'Lütfen bir fotoğraf veya video seçin.'], 400);
}
$caption    = normalize_story_caption((string)($payload['caption'] ?? ''));
try {
    $sticker = normalize_story_sticker(isset($payload['sticker']) ? (string)$payload['sticker'] : null);
} catch (InvalidArgumentException $ex) {
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}
$audience = story_audience($payload['audience'] ?? null);
if ($audience === null) {
    json_response(['status' => 'error', 'message' => 'Geçersiz hedef kitle.'], 400);
}
// A close-friends story with nobody on the list is refused, never posted
// to everyone instead.
if ($audience === 'CLOSE_FRIENDS') {
    $cf = $pdo->prepare('SELECT COUNT(*) FROM close_friends WHERE owner_user_id = :me');
    $cf->execute([':me' => $uid]);
    if ((int)$cf->fetchColumn() === 0) {
        json_response(['status' => 'error', 'errorCode' => 'CLOSE_FRIENDS_EMPTY',
            'message' => 'Yakın arkadaş listen boş. Önce listeye kişi ekle.'], 400);
    }
}
$durationMs = filter_var($payload['durationMs'] ?? null, FILTER_VALIDATE_INT, ['options' => ['min_range' => 0]]);

// Decide image vs video from the bytes, never from the extension.
$fh     = fopen((string)$_FILES['media']['tmp_name'], 'rb');
$header = $fh !== false ? (string)fread($fh, 12) : '';
if ($fh !== false) {
    fclose($fh);
}
$isVideo = detect_video_container($header) !== null;

try {
    if ($isVideo) {
        if (is_int($durationMs) && $durationMs > USTANOMI_STORY_VIDEO_MAX_MS) {
            throw new RuntimeException('Hikâye videosu en fazla ' . (USTANOMI_STORY_VIDEO_MAX_MS / 1000) . ' saniye olabilir.');
        }
        $media     = validate_uploaded_video($_FILES['media']);
        $mediaType = 'VIDEO';
        $shownMs   = is_int($durationMs) && $durationMs > 0 ? $durationMs : USTANOMI_STORY_VIDEO_MAX_MS;
    } else {
        $media     = validate_uploaded_file_magic($_FILES['media'], false, USTANOMI_STORY_IMAGE_MAX_B);
        require_once __DIR__ . '/../includes/safe-image.php';
        $media = sanitize_upload_image($_FILES['media']['tmp_name'], $media, USTANOMI_STORY_IMAGE_MAX_B);
        $mediaType = 'IMAGE';
        $shownMs   = USTANOMI_STORY_IMAGE_MS;
    }
} catch (RuntimeException $ex) {
    log_security_audit('STORY_UPLOAD_REJECTED', 'STORY', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
}

$dir = dirname(__DIR__) . '/uploads/' . ($audience === 'CLOSE_FRIENDS' ? USTANOMI_STORY_PRIVATE_DIR : 'stories');
if (!is_dir($dir) && !mkdir($dir, 0750, true) && !is_dir($dir)) {
    json_response(['status' => 'error', 'message' => 'Depolama alanı hazırlanamadı.'], 500);
}
$dest = $dir . '/' . $media['stored_filename'];
if (!move_uploaded_file((string)$_FILES['media']['tmp_name'], $dest)) {
    json_response(['status' => 'error', 'message' => 'Dosya kaydedilemedi.'], 500);
}
@chmod($dest, 0640);
if ($mediaType === 'VIDEO') {
    // Measured on the server, then made playable everywhere (includes/video-upload.php).
    try {
        $measured = trusted_video_duration($dest, is_int($durationMs) ? $durationMs : null,
            USTANOMI_STORY_VIDEO_MAX_MS, 'Hikâye videosu en fazla ' . (USTANOMI_STORY_VIDEO_MAX_MS / 1000) . ' saniye olabilir.');
    } catch (RuntimeException $ex) {
        @unlink($dest);
        log_security_audit('STORY_UPLOAD_REJECTED', 'STORY', null, ['exception_type' => get_debug_type($ex)]);
        json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
    }
    $shownMs   = $measured['duration_ms'];
    $delivered = make_video_streamable($dest, $measured['probe']);
    if ($delivered !== null) {
        $dest  = $dir . '/' . $delivered['stored_filename'];
        $media = ['stored_filename' => $delivered['stored_filename'], 'mime' => $delivered['mime'], 'size' => $delivered['size']] + $media;
    } else {
        @unlink($dest);
        json_response(['status' => 'error', 'message' => 'Video güvenli biçimde işlenemedi.'], 503);
    }
}

try {
    $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
    // Story row and its close-friends audience snapshot land together: a
    // story must never exist without the list that may see it.
    $pdo->beginTransaction();
    $pdo->prepare(
        'INSERT INTO pro_stories (author_user_id, media_type, media_filename, media_mime, media_size_bytes,
                                  duration_ms, caption, audience, client_request_id, sticker_json, created_at, expires_at)
         VALUES (:u, :type, :file, :mime, :size, :dur, :cap, :aud, :req, :sticker, :created, :expires)'
    )->execute([
        ':u'       => $uid,
        ':type'    => $mediaType,
        ':file'    => $media['stored_filename'],
        ':mime'    => $media['mime'],
        ':size'    => $media['size'],
        ':dur'     => $shownMs,
        ':cap'     => $caption,
        ':sticker' => $sticker === null ? null : json_encode($sticker, JSON_UNESCAPED_UNICODE),
        ':aud'     => $audience,
        ':req'     => $requestId,
        ':created' => $now->format('Y-m-d H:i:s'),
        ':expires' => story_expires_at($now),
    ]);
    $id = (int)$pdo->lastInsertId();
    if ($audience === 'CLOSE_FRIENDS') {
        // Snapshot: who is on the list now. People added later never see it.
        $pdo->prepare('INSERT IGNORE INTO story_audience (story_id, user_id)
             SELECT :s, friend_user_id FROM close_friends WHERE owner_user_id = :me')
            ->execute([':s' => $id, ':me' => $uid]);
    }
    $pdo->commit();
} catch (Throwable $ex) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    @unlink($dest);
    // Two requests with one retry key raced: the other one made the story.
    if ($requestId !== null && $ex instanceof PDOException && (string)$ex->getCode() === '23000') {
        story_return_existing($pdo, $uid, $requestId);
    }
    log_security_audit('STORY_DB_FAILED', 'STORY', null, ['exception_type' => get_debug_type($ex)]);
    json_response(['status' => 'error', 'message' => 'Hikâye kaydedilemedi, lütfen tekrar deneyin.'], 500);
}
log_security_audit('STORY_SHARED', 'STORY', (string)$id, ['type' => $mediaType, 'audience' => $audience]);

json_response([
    'status' => 'ok',
    'story'  => [
        'id'         => $id,
        'mediaType'  => $mediaType,
        'mediaUrl'   => story_media_url_for($id, $audience, $media['stored_filename']),
        'closeFriends' => $audience === 'CLOSE_FRIENDS',
        'durationMs' => $shownMs,
        'caption'    => e($caption),
        'sticker'    => $sticker,
        'createdAt'  => $now->format('Y-m-d H:i:s'),
        'expiresAt'  => story_expires_at($now),
        'seen'       => true,
    ],
], 201);
