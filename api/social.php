<?php
declare(strict_types=1);

/**
 * Social layer for the app: likes, saves, follows, comments, pro profiles.
 *
 * GET  ?action=state&ids=1,2,3        -> which posts I liked / saved (auth)
 * GET  ?action=comments&talentPostId=  -> visible comments, newest first
 * GET  ?action=profile&handle=         -> pro profile, stats, videos, isFollowing
 * GET  ?action=saved                   -> my saved videos (auth)
 * GET  ?action=blocked                 -> users I blocked (auth)
 * POST {action: like|save|follow, targetId, on: bool}   idempotent toggle (auth)
 * POST {action: comment, talentPostId, body}             (auth)
 * POST {action: delete_comment, commentId}               own comments only (auth)
 * POST {action: block|unblock, targetId}                 (auth); block drops follows both ways
 * POST {action: delete_post, postId}                      own posts only: soft delete (moderation_state
 *                                                         DELETED, file kept for a 30-day retention window)
 * POST {action: update_post, postId, skillTitle, description, startingPriceTl}   own posts only
 *
 * Content by users who blocked the viewer, or whom the viewer blocked, is
 * hidden everywhere (blocked_filter_sql in includes/social.php).
 */

require_once __DIR__ . '/../includes/media-quarantine.php';
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/business_profile.php';
require_once __DIR__ . '/../includes/video-upload.php';
require_once __DIR__ . '/../includes/video-hls.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/avatar.php';
require_once __DIR__ . '/../includes/photo-posts.php';
require_once __DIR__ . '/../includes/post_gifts.php';
require_once __DIR__ . '/../includes/pro-details.php';
require_once __DIR__ . '/../includes/feed-stats.php';
require_once __DIR__ . '/../includes/sounds.php';
init_secure_session();

$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
$pdo    = db();

/** Talent post as the app's feed card expects it. */
/** Post rows with their photos (photo posts) in one extra query. */
function social_posts(PDO $pdo, array $rows): array
{
    $types = [];
    foreach ($rows as $r) {
        $types[(int)$r['id']] = (string)($r['media_type'] ?? 'VIDEO');
    }
    return with_post_photos($pdo, array_map('social_post_row', $rows), $types);
}

function social_post_row(array $r): array
{
    $studioObj = isset($r['studio_json']) && $r['studio_json'] !== null && $r['studio_json'] !== ''
        ? json_decode((string)$r['studio_json'], true)
        : null;
    return [
        'id'            => (int)$r['id'],
        'proUserId'     => (int)$r['author_user_id'],
        'proHandle'     => '@' . e(ltrim((string)$r['pro_handle'], '@')),
        'clusterCode'   => e((string)$r['cluster_code']),
        'skillTitle'    => e((string)$r['skill_title']),
        'description'   => e((string)$r['description']),
        'startingPriceKurus' => (int)($r['starting_price_kurus'] ?? 0),
        'likesCount'    => (int)$r['likes_count'],
        'repostsCount'  => (int)($r['reposts_count'] ?? 0),
        'soundTitle'    => studio_sound_title(isset($r['sound_id']) ? (string)$r['sound_id'] : null),
        'studio'        => is_array($studioObj) ? $studioObj : null,
        'workRequestsCount' => (int)($r['work_requests_count'] ?? 0),
        ...post_gift_fields($r),
        'viewsCount'    => (int)($r['views_count'] ?? 0),
        'commentsCount' => (int)($r['comments_count'] ?? 0),
        'videoUrl'      => showcase_video_url($r['video_filename'] !== null ? (string)$r['video_filename'] : null),
        'hlsUrl'        => hls_url_for_row($r),
        'posterUrl'     => showcase_poster_url(($r['poster_filename'] ?? null) !== null ? (string)$r['poster_filename'] : null),
        'createdAt'     => (string)$r['created_at'],
    ];
}

/** Comment columns for comment_row(); binds :viewer (0 for guests). */
const SOCIAL_COMMENT_COLUMNS = 'c.id, c.user_id, c.parent_comment_id, c.body, c.created_at, c.pinned_at,
    u.full_name, COALESCE(sp.handle, u.handle) AS handle,
    (SELECT COUNT(*) FROM talent_comment_likes cl WHERE cl.comment_id = c.id) AS likes_count,
    (SELECT COUNT(*) FROM talent_comments rc WHERE rc.parent_comment_id = c.id AND rc.moderation_state = "VISIBLE") AS replies_count,
    EXISTS (SELECT 1 FROM talent_comment_likes ml WHERE ml.comment_id = c.id AND ml.user_id = :viewer) AS liked_by_me';

const SOCIAL_POST_COLUMNS = 'p.id, p.author_user_id, p.pro_handle, p.cluster_code, p.skill_title, p.description,
    p.starting_price_kurus, p.media_type, p.likes_count, p.reposts_count, p.studio_json, p.sound_id,
    p.views_count, p.comments_count, p.work_requests_count, p.total_gift_coins,
    p.video_filename, p.poster_filename, p.created_at';

if ($method === 'GET') {
    $action = (string)($_GET['action'] ?? '');

    if ($action === 'comments') {
        $postId = social_id($_GET['talentPostId'] ?? null);
        if ($postId === null) {
            json_response(['status' => 'error', 'message' => 'Geçersiz video.'], 400);
        }
        $me     = (int)($_SESSION['user_id'] ?? 0);
        $params = [':p' => $postId];
        $filter = '';
        if ($me > 0) {
            $filter        = ' AND ' . blocked_filter_sql('c.user_id', ':me');
            $params[':me'] = $me;
        }
        // Top-level comments only (replies load per comment); pinned first.
        $params[':viewer'] = $me;
        $stmt = $pdo->prepare(
            'SELECT ' . SOCIAL_COMMENT_COLUMNS . '
             FROM talent_comments c
             JOIN talent_posts tp ON tp.id = c.talent_post_id AND tp.moderation_state = "VISIBLE"
             JOIN users u ON u.id = c.user_id AND u.is_suspended = 0
             LEFT JOIN pro_social_profiles sp ON sp.user_id = c.user_id
             WHERE c.talent_post_id = :p AND c.parent_comment_id IS NULL
               AND c.moderation_state = "VISIBLE"' . $filter . '
             ORDER BY (c.pinned_at IS NULL), c.pinned_at DESC, c.id DESC LIMIT 100'
        );
        $stmt->execute($params);
        $comments = array_map(static fn(array $r): array => comment_row($r, $me), $stmt->fetchAll());
        json_response(['status' => 'ok', 'comments' => $comments]);
    }

    if ($action === 'comment_replies') {
        $parentId = social_id($_GET['commentId'] ?? null);
        if ($parentId === null) {
            json_response(['status' => 'error', 'message' => 'Geçersiz yorum.'], 400);
        }
        $me     = (int)($_SESSION['user_id'] ?? 0);
        $params = [':c' => $parentId, ':viewer' => $me];
        $filter = '';
        if ($me > 0) {
            $filter        = ' AND ' . blocked_filter_sql('c.user_id', ':me');
            $params[':me'] = $me;
        }
        // Oldest first, as a conversation reads; parent must still be visible.
        $stmt = $pdo->prepare(
            'SELECT ' . SOCIAL_COMMENT_COLUMNS . '
             FROM talent_comments c
             JOIN talent_comments pc ON pc.id = c.parent_comment_id AND pc.moderation_state = "VISIBLE"
             JOIN talent_posts tp ON tp.id = pc.talent_post_id AND tp.moderation_state = "VISIBLE"
             JOIN users u ON u.id = c.user_id AND u.is_suspended = 0
             LEFT JOIN pro_social_profiles sp ON sp.user_id = c.user_id
             WHERE c.parent_comment_id = :c AND c.moderation_state = "VISIBLE"' . $filter . '
             ORDER BY c.id ASC LIMIT 100'
        );
        $stmt->execute($params);
        $replies = array_map(static fn(array $r): array => comment_row($r, $me), $stmt->fetchAll());
        json_response(['status' => 'ok', 'comments' => $replies]);
    }

    if ($action === 'profile') {
        $handle = normalize_handle((string)($_GET['handle'] ?? ''));
        if ($handle === null) {
            json_response(['status' => 'error', 'message' => 'Geçersiz kullanıcı adı.'], 400);
        }
        $p = $pdo->prepare(
            // Every account has a profile; the pro columns are NULL for one
            // without a pro_social_profiles row and fall back below.
            'SELECT u.id AS user_id, COALESCE(sp.handle, u.handle) AS handle, sp.user_id AS pro_row,
                    sp.profession_title, sp.cluster_code, sp.city, sp.district,
                    sp.followers_count, sp.response_time_minutes, sp.rating_avg, sp.rating_count,
                    sp.availability_mode, sp.open_hour, sp.close_hour, sp.price_menu_json,
                    u.full_name, u.avatar_path, u.is_verified_master,
                    (SELECT COUNT(*) FROM pro_follows cf WHERE cf.target_user_id = u.id) AS follows_count
             FROM users u LEFT JOIN pro_social_profiles sp ON sp.user_id = u.id
             WHERE (u.handle = :h OR sp.handle = :h2) AND u.is_suspended = 0 AND u.is_active = 1
             ORDER BY sp.user_id IS NULL LIMIT 1'
        );
        $p->execute([':h' => $handle, ':h2' => $handle]);
        $pro = $p->fetch();
        if (!$pro) {
            json_response(['status' => 'error', 'message' => 'Uzman bulunamadı.'], 404);
        }
        $hasProRow = $pro['pro_row'] !== null;
        if (!$hasProRow) {
            // Not a pro: no trade, hours or prices, and the city stays private.
            $pro = array_merge($pro, [
                'profession_title' => '', 'cluster_code' => '', 'city' => '', 'district' => '',
                'followers_count' => (int)$pro['follows_count'], 'response_time_minutes' => 0,
                'availability_mode' => 'CLOSED', 'open_hour' => 0, 'close_hour' => 0, 'price_menu_json' => null,
            ]);
        }
        $proId = (int)$pro['user_id'];
        $me    = (int)($_SESSION['user_id'] ?? 0);
        $isBlocked = false;
        if ($me > 0 && $me !== $proId) {
            // The pro blocked me: the profile does not exist for me.
            $bb = $pdo->prepare('SELECT 1 FROM user_blocks WHERE blocker_user_id = :p AND blocked_user_id = :me');
            $bb->execute([':p' => $proId, ':me' => $me]);
            if ($bb->fetchColumn()) {
                json_response(['status' => 'error', 'message' => 'Uzman bulunamadı.'], 404);
            }
            $ib = $pdo->prepare('SELECT 1 FROM user_blocks WHERE blocker_user_id = :me AND blocked_user_id = :p');
            $ib->execute([':me' => $me, ':p' => $proId]);
            $isBlocked = (bool)$ib->fetchColumn();
        }
        $postRows = [];
        $postsCount = 0;
        $likesTotal = 0;
        $completedJobsCount = 0;
        $giftFields = profile_gift_fields($postRows, false);
        if (!$isBlocked) {
            $posts = $pdo->prepare('SELECT ' . SOCIAL_POST_COLUMNS . hls_columns_sql('p.') . ' FROM talent_posts p
                 WHERE p.author_user_id = :u AND p.moderation_state = "VISIBLE" ORDER BY p.id DESC LIMIT 60');
            $posts->execute([':u' => $proId]);
            $postRows = social_posts($pdo, $posts->fetchAll());
            $giftFields = profile_gift_fields($postRows, (int)$pro['is_verified_master'] === 1);
            $agg = $pdo->prepare(
                'SELECT COUNT(*) AS posts_count,
                        COALESCE(SUM(likes_count), 0) AS likes_total
                 FROM talent_posts
                 WHERE author_user_id = :u AND moderation_state = "VISIBLE"'
            );
            $agg->execute([':u' => $proId]);
            $aggRow = $agg->fetch() ?: [];
            $postsCount = (int)($aggRow['posts_count'] ?? count($postRows));
            $likesTotal = (int)($aggRow['likes_total'] ?? 0);
            if ($hasProRow) {
                $cj = $pdo->prepare(
                    'SELECT COUNT(*) FROM service_requests
                     WHERE master_id = :u AND escrow_status = "CUSTOMER_APPROVED_RELEASED"'
                );
                $cj->execute([':u' => $proId]);
                $completedJobsCount = (int)$cj->fetchColumn();
            }
        }
        $isFollowing = false;
        if ($me > 0) {
            $f = $pdo->prepare('SELECT 1 FROM pro_follows WHERE follower_user_id = :me AND target_user_id = :p');
            $f->execute([':me' => $me, ':p' => $proId]);
            $isFollowing = (bool)$f->fetchColumn();
        }
        // Someone else opened this profile: one visit for the admin feed numbers.
        if ($me !== $proId) {
            feed_counter_bump(db(), 'profile_views');
        }
        json_response([
            'status'  => 'ok',
            'profile' => [
                'userId'              => $proId,
                'handle'              => '@' . e((string)$pro['handle']),
                'displayName'         => e((string)$pro['full_name']),
                'avatarUrl'           => avatar_public_url($pro['avatar_path'] !== null ? (string)$pro['avatar_path'] : null),
                'professionTitle'     => e((string)$pro['profession_title']),
                'clusterCode'         => e((string)$pro['cluster_code']),
                'city'                => e((string)$pro['city']),
                'district'            => e((string)$pro['district']),
                // False for an account that only shares and follows (no pro profile).
                'isPro'               => $hasProRow,
                'isVerifiedPro'       => (int)$pro['is_verified_master'] === 1,
                'followersCount'      => (int)$pro['followers_count'],
                'postsCount'          => $postsCount,
                'likesTotal'          => $likesTotal,
                'completedJobsCount'  => $completedJobsCount,
                'responseTimeMinutes' => (int)$pro['response_time_minutes'],
                'ratingAvg'           => round((float)($pro['rating_avg'] ?? 0), 2),
                'ratingCount'         => (int)($pro['rating_count'] ?? 0),
                ...$giftFields,
                'availabilityMode'    => (string)$pro['availability_mode'],
                'openHour'            => (int)$pro['open_hour'],
                'closeHour'           => (int)$pro['close_hour'],
                'openNow'             => pro_open_now((string)$pro['availability_mode'], (int)$pro['open_hour'], (int)$pro['close_hour'], pro_istanbul_hour(time())),
                // Plain text: pro_price_item() strips angle brackets on the way in and out.
                'priceMenu'           => pro_price_menu_read($pro['price_menu_json'] !== null ? (string)$pro['price_menu_json'] : null),
                'isFollowing'         => $isFollowing,
                'isBlocked'           => $isBlocked,
                'isMe'                => $me === $proId,
                // Verified business details, or null (includes/business_profile.php).
                'business'            => business_profile_for($pdo, $proId),
            ],
            'posts' => $postRows,
        ]);
    }

    // Remaining GET actions need a signed-in user.
    $user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);

    if ($action === 'state') {
        $ids = parse_id_list((string)($_GET['ids'] ?? ''));
        if ($ids === []) {
            json_response(['status' => 'ok', 'liked' => [], 'saved' => [], 'reposted' => [], 'following' => []]);
        }
        $in = implode(',', array_fill(0, count($ids), '?'));
        $liked = $pdo->prepare("SELECT talent_post_id FROM talent_likes WHERE user_id = ? AND talent_post_id IN ($in)");
        $liked->execute([$user['id'], ...$ids]);
        $saved = $pdo->prepare("SELECT talent_post_id FROM talent_saves WHERE user_id = ? AND talent_post_id IN ($in)");
        $saved->execute([$user['id'], ...$ids]);
        $reposted = $pdo->prepare("SELECT talent_post_id FROM talent_reposts WHERE user_id = ? AND talent_post_id IN ($in)");
        $reposted->execute([$user['id'], ...$ids]);
        // Authors of these posts the viewer follows (drives the feed's + badge).
        $following = $pdo->prepare("SELECT DISTINCT p.author_user_id FROM talent_posts p
             JOIN pro_follows f ON f.target_user_id = p.author_user_id AND f.follower_user_id = ?
             WHERE p.id IN ($in)");
        $following->execute([$user['id'], ...$ids]);
        json_response([
            'status'    => 'ok',
            'liked'     => array_map('intval', $liked->fetchAll(PDO::FETCH_COLUMN)),
            'saved'     => array_map('intval', $saved->fetchAll(PDO::FETCH_COLUMN)),
            'reposted'  => array_map('intval', $reposted->fetchAll(PDO::FETCH_COLUMN)),
            'following' => array_map('intval', $following->fetchAll(PDO::FETCH_COLUMN)),
        ]);
    }

    if ($action === 'saved') {
        $stmt = $pdo->prepare('SELECT ' . SOCIAL_POST_COLUMNS . hls_columns_sql('p.') . ' FROM talent_saves s
             JOIN talent_posts p ON p.id = s.talent_post_id
             WHERE s.user_id = :u AND p.moderation_state = "VISIBLE"
               AND ' . blocked_filter_sql('p.author_user_id', ':me') . '
             ORDER BY s.created_at DESC LIMIT 100');
        $stmt->execute([':u' => $user['id'], ':me' => $user['id']]);
        json_response(['status' => 'ok', 'posts' => social_posts($pdo, $stmt->fetchAll())]);
    }

    if ($action === 'liked') {
        // "Beğenilenler" tab: only the user sees it (requires their session).
        $stmt = $pdo->prepare('SELECT ' . SOCIAL_POST_COLUMNS . hls_columns_sql('p.') . ' FROM talent_likes l
             JOIN talent_posts p ON p.id = l.talent_post_id
             WHERE l.user_id = :u AND p.moderation_state = "VISIBLE"
               AND ' . blocked_filter_sql('p.author_user_id', ':me') . '
             ORDER BY l.created_at DESC LIMIT 100');
        $stmt->execute([':u' => $user['id'], ':me' => $user['id']]);
        json_response(['status' => 'ok', 'posts' => social_posts($pdo, $stmt->fetchAll())]);
    }

    if ($action === 'blocked') {
        $stmt = $pdo->prepare(
            'SELECT b.blocked_user_id, u.full_name, COALESCE(sp.handle, u.handle) AS handle
             FROM user_blocks b
             JOIN users u ON u.id = b.blocked_user_id
             LEFT JOIN pro_social_profiles sp ON sp.user_id = b.blocked_user_id
             WHERE b.blocker_user_id = :me ORDER BY b.created_at DESC LIMIT 500'
        );
        $stmt->execute([':me' => $user['id']]);
        $blocked = array_map(static fn(array $r): array => [
            'userId'      => (int)$r['blocked_user_id'],
            'handle'      => $r['handle'] !== null ? '@' . e((string)$r['handle']) : null,
            'displayName' => e((string)$r['full_name']),
        ], $stmt->fetchAll());
        json_response(['status' => 'ok', 'blocked' => $blocked]);
    }

    // Own lists only: nobody else's followers / following are ever returned.
    if ($action === 'followers' || $action === 'following') {
        $mine  = $action === 'followers' ? 'f.target_user_id' : 'f.follower_user_id';
        $other = $action === 'followers' ? 'f.follower_user_id' : 'f.target_user_id';
        $stmt  = $pdo->prepare(
            "SELECT $other AS user_id, u.full_name, u.avatar_path, COALESCE(sp.handle, u.handle) AS handle,
                    EXISTS (SELECT 1 FROM pro_follows mf
                            WHERE mf.follower_user_id = :me2 AND mf.target_user_id = $other) AS i_follow
             FROM pro_follows f
             JOIN users u ON u.id = $other AND u.is_suspended = 0 AND u.is_active = 1
             LEFT JOIN pro_social_profiles sp ON sp.user_id = $other
             WHERE $mine = :me
             ORDER BY f.created_at DESC LIMIT " . SOCIAL_FOLLOW_LIST_LIMIT
        );
        $stmt->execute([':me' => $user['id'], ':me2' => $user['id']]);
        $people = array_map(
            static fn(array $r): array => follow_list_row($r, avatar_public_url($r['avatar_path'] !== null ? (string)$r['avatar_path'] : null)),
            $stmt->fetchAll()
        );
        json_response(['status' => 'ok', 'people' => $people]);
    }

    json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);
$user   = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
$action = (string)($payload['action'] ?? '');
$uid    = (int)$user['id'];

if (isset(USTANOMI_SOCIAL_TOGGLES[$action])) {
    enforce_waf_rate_limit('social_toggle', 120, 60);
    $cfg      = USTANOMI_SOCIAL_TOGGLES[$action];
    $targetId = social_id($payload['targetId'] ?? null);
    $on       = filter_var($payload['on'] ?? true, FILTER_VALIDATE_BOOLEAN);
    if ($targetId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz hedef.'], 400);
    }

    // The target must exist and be visible; nobody follows themselves.
    if ($action === 'follow') {
        if ($targetId === $uid) {
            json_response(['status' => 'error', 'message' => 'Kendinizi takip edemezsiniz.'], 400);
        }
        // Any account can be followed; a suspended or closed one cannot gain followers.
        $chk = $pdo->prepare('SELECT 1 FROM users WHERE id = :id AND is_suspended = 0 AND is_active = 1 AND deleted_at IS NULL');
    } else {
        $chk = $pdo->prepare('SELECT author_user_id FROM talent_posts WHERE id = :id AND moderation_state = "VISIBLE"');
    }
    $chk->execute([':id' => $targetId]);
    $found = $chk->fetchColumn();
    if (!$found) {
        json_response(['status' => 'error', 'message' => 'İçerik bulunamadı.'], 404);
    }
    // Blocks cut every interaction, not only following.
    $other = $action === 'follow' ? $targetId : (int)$found;
    if ($action === 'repost' && $other === $uid) {
        json_response(['status' => 'error', 'message' => 'Kendi gönderinizi yeniden paylaşamazsınız.'], 400);
    }
    if ($on && is_blocked_between($pdo, $uid, $other)) {
        json_response(['status' => 'error', 'message' => $action === 'follow'
            ? 'Bu kullanıcıyı takip edemezsiniz.' : 'Bu içerikle etkileşim kuramazsınız.'], 403);
    }

    $pdo->beginTransaction();
    try {
        if ($on) {
            $w = $pdo->prepare("INSERT IGNORE INTO {$cfg['table']} ({$cfg['owner']}, {$cfg['target']}) VALUES (:o, :t)");
        } else {
            $w = $pdo->prepare("DELETE FROM {$cfg['table']} WHERE {$cfg['owner']} = :o AND {$cfg['target']} = :t");
        }
        $w->execute([':o' => $uid, ':t' => $targetId]);
        // Counters move only when the relation actually changed: repeat taps are no-ops.
        if ($w->rowCount() === 1 && $cfg['counter'] !== null) {
            $counterTable = $action === 'follow' ? 'pro_social_profiles' : 'talent_posts';
            $key          = $action === 'follow' ? 'user_id' : 'id';
            $extra        = $action === 'like' ? ', trending_score = trending_score ' . ($on ? '+ 2' : '- LEAST(trending_score, 2)') : '';
            $c = $pdo->prepare("UPDATE $counterTable SET " . counter_delta_sql($cfg['counter'], $on) . "$extra WHERE $key = :t");
            $c->execute([':t' => $targetId]);
        }
        $changed = $w->rowCount() === 1;
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    if ($action === 'follow' && $on && $changed) {
        // Follow / unfollow / follow again is one notification a day, not a flood.
        $title  = ($user['full_name'] ?? 'Bir kullanıcı') . ' seni takip etmeye başladı';
        $recent = $pdo->prepare("SELECT 1 FROM user_notifications WHERE user_id = :t AND notif_type = 'NEW_FOLLOWER'
            AND title = :ti AND created_at > NOW() - INTERVAL 1 DAY LIMIT 1");
        $recent->execute([':t' => $targetId, ':ti' => mb_substr($title, 0, 120)]);
        if (!$recent->fetchColumn()) {
            notify_user($pdo, $targetId, 'NEW_FOLLOWER', $title);
        }
    }
    if ($action === 'like' && $on && $changed) {
        $p = $pdo->prepare('SELECT author_user_id, pro_handle, skill_title FROM talent_posts WHERE id = :id');
        $p->execute([':id' => $targetId]);
        $post = $p->fetch();
        // Not across a block in either direction.
        if ($post && !is_blocked_between($pdo, $uid, (int)$post['author_user_id'])) {
            notify_like($pdo, (int)$post['author_user_id'], $uid, (string)($user['full_name'] ?? ''),
                (string)($post['skill_title'] ?? ''), '/pro/' . ltrim((string)$post['pro_handle'], '@'));
        }
    }
    json_response(['status' => 'ok', 'action' => $action, 'targetId' => $targetId, 'on' => $on]);
}

if ($action === 'comment') {
    enforce_waf_rate_limit('social_comment', 20, 600);
    $postId = social_id($payload['talentPostId'] ?? null);
    try {
        $body = normalize_comment_body((string)($payload['body'] ?? ''));
    } catch (InvalidArgumentException $ex) {
        json_response(['status' => 'error', 'message' => e($ex->getMessage())], 400);
    }
    if ($postId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz video.'], 400);
    }
    $chk = $pdo->prepare('SELECT author_user_id, pro_handle FROM talent_posts WHERE id = :id AND moderation_state = "VISIBLE"');
    $chk->execute([':id' => $postId]);
    $post = $chk->fetch();
    if (!$post) {
        json_response(['status' => 'error', 'message' => 'Video bulunamadı.'], 404);
    }
    if (is_blocked_between($pdo, $uid, (int)$post['author_user_id'])) {
        json_response(['status' => 'error', 'message' => 'Bu videoya yorum yapamazsınız.'], 403);
    }
    // Reply: attaches to the top-level comment (one level deep).
    $rootId      = null;
    $replyTarget = null;
    if (($payload['parentCommentId'] ?? null) !== null) {
        $parentId = social_id($payload['parentCommentId']);
        $parent   = false;
        if ($parentId !== null) {
            $pq = $pdo->prepare('SELECT id, talent_post_id, parent_comment_id, user_id, moderation_state FROM talent_comments WHERE id = :id');
            $pq->execute([':id' => $parentId]);
            $parent = $pq->fetch();
        }
        $rootId = comment_reply_root($parent, $postId);
        if ($rootId === null) {
            json_response(['status' => 'error', 'message' => 'Yanıtlanan yorum bulunamadı.'], 404);
        }
        $replyTarget = (int)$parent['user_id'];
        if (is_blocked_between($pdo, $uid, $replyTarget)) {
            json_response(['status' => 'error', 'message' => 'Bu yoruma yanıt veremezsiniz.'], 403);
        }
    }
    $pdo->beginTransaction();
    try {
        $ins = $pdo->prepare('INSERT INTO talent_comments (talent_post_id, user_id, parent_comment_id, body) VALUES (:p, :u, :pc, :b)');
        $ins->execute([':p' => $postId, ':u' => $uid, ':pc' => $rootId, ':b' => $body]);
        $id = (int)$pdo->lastInsertId();
        $pdo->prepare('UPDATE talent_posts SET ' . counter_delta_sql('comments_count', true) . ' WHERE id = :p')
            ->execute([':p' => $postId]);
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    $link = '/pro/' . ltrim((string)$post['pro_handle'], '@');
    notify_mentions($pdo, $uid, (string)($user['full_name'] ?? ''), $body, 'bir yorumda', $link);
    if ($replyTarget !== null && $replyTarget !== $uid) {
        notify_user($pdo, $replyTarget, 'NEW_COMMENT',
            ($user['full_name'] ?? 'Bir kullanıcı') . ' yorumuna yanıt verdi', mb_substr($body, 0, 120), $link);
    }
    if ((int)$post['author_user_id'] !== $uid && (int)$post['author_user_id'] !== $replyTarget) {
        notify_user($pdo, (int)$post['author_user_id'], 'NEW_COMMENT',
            ($user['full_name'] ?? 'Bir kullanıcı') . ' videona yorum yaptı',
            mb_substr($body, 0, 120), $link);
    }
    json_response(['status' => 'ok', 'comment' => comment_row([
        'id' => $id, 'user_id' => $uid, 'parent_comment_id' => $rootId,
        'full_name' => (string)($user['full_name'] ?? ''), 'handle' => null,
        'body' => $body, 'created_at' => gmdate('Y-m-d H:i:s'),
    ], $uid)], 201);
}

if ($action === 'delete_comment') {
    $commentId = social_id($payload['commentId'] ?? null);
    $row = null;
    if ($commentId !== null) {
        $q = $pdo->prepare('SELECT c.talent_post_id, c.user_id, c.parent_comment_id, c.moderation_state, p.author_user_id
            FROM talent_comments c JOIN talent_posts p ON p.id = c.talent_post_id WHERE c.id = :id');
        $q->execute([':id' => $commentId]);
        $row = $q->fetch();
    }
    // The author or the owner of the post it sits under may remove it. Same
    // answer for "missing" and "not yours": comment ids are not revealed.
    $mayDelete = $row && ((int)$row['user_id'] === $uid || (int)$row['author_user_id'] === $uid);
    if (!$mayDelete || $row['moderation_state'] !== 'VISIBLE') {
        json_response(['status' => 'error', 'message' => 'Yorum bulunamadı.'], 404);
    }
    $pdo->beginTransaction();
    try {
        // A top-level comment takes its visible replies with it; the post's
        // comments_count drops by all of them.
        $removed = 1;
        if ($row['parent_comment_id'] === null) {
            $r = $pdo->prepare('UPDATE talent_comments SET moderation_state = "DELETED" WHERE parent_comment_id = :id AND moderation_state = "VISIBLE"');
            $r->execute([':id' => $commentId]);
            $removed += $r->rowCount();
        }
        $pdo->prepare('UPDATE talent_comments SET moderation_state = "DELETED", pinned_at = NULL WHERE id = :id')->execute([':id' => $commentId]);
        $pdo->prepare('UPDATE talent_posts SET comments_count = GREATEST(comments_count, :n) - :n2 WHERE id = :p')
            ->execute([':n' => $removed, ':n2' => $removed, ':p' => (int)$row['talent_post_id']]);
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    json_response(['status' => 'ok', 'commentId' => $commentId]);
}

if ($action === 'like_comment') {
    enforce_waf_rate_limit('social_toggle', 120, 60);
    $commentId = social_id($payload['commentId'] ?? null);
    $on        = filter_var($payload['on'] ?? true, FILTER_VALIDATE_BOOLEAN);
    $row       = false;
    if ($commentId !== null) {
        $q = $pdo->prepare('SELECT c.user_id FROM talent_comments c
             JOIN talent_posts p ON p.id = c.talent_post_id AND p.moderation_state = "VISIBLE"
             WHERE c.id = :id AND c.moderation_state = "VISIBLE"');
        $q->execute([':id' => $commentId]);
        $row = $q->fetch();
    }
    if (!$row || is_blocked_between($pdo, $uid, (int)$row['user_id'])) {
        json_response(['status' => 'error', 'message' => 'Yorum bulunamadı.'], 404);
    }
    $w = $on
        ? $pdo->prepare('INSERT IGNORE INTO talent_comment_likes (user_id, comment_id) VALUES (:u, :c)')
        : $pdo->prepare('DELETE FROM talent_comment_likes WHERE user_id = :u AND comment_id = :c');
    $w->execute([':u' => $uid, ':c' => $commentId]);
    json_response(['status' => 'ok', 'commentId' => $commentId, 'on' => $on]);
}

if ($action === 'pin_comment') {
    $commentId = social_id($payload['commentId'] ?? null);
    $on        = filter_var($payload['on'] ?? true, FILTER_VALIDATE_BOOLEAN);
    $row       = false;
    if ($commentId !== null) {
        $q = $pdo->prepare('SELECT c.talent_post_id, c.parent_comment_id, c.moderation_state, p.author_user_id
             FROM talent_comments c JOIN talent_posts p ON p.id = c.talent_post_id
             WHERE c.id = :id');
        $q->execute([':id' => $commentId]);
        $row = $q->fetch();
    }
    // Same 404 for "missing" and "not your post".
    if (!$row || !can_pin_comment($row, (int)$row['author_user_id'], $uid)) {
        json_response(['status' => 'error', 'message' => 'Yorum bulunamadı.'], 404);
    }
    $pdo->beginTransaction();
    try {
        // One pinned comment per post.
        $pdo->prepare('UPDATE talent_comments SET pinned_at = NULL WHERE talent_post_id = :p AND pinned_at IS NOT NULL')
            ->execute([':p' => (int)$row['talent_post_id']]);
        if ($on) {
            $pdo->prepare('UPDATE talent_comments SET pinned_at = UTC_TIMESTAMP() WHERE id = :id')->execute([':id' => $commentId]);
        }
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    json_response(['status' => 'ok', 'commentId' => $commentId, 'pinned' => $on]);
}

if ($action === 'block' || $action === 'unblock') {
    enforce_waf_rate_limit('social_block', 60, 60);
    $targetId = social_id($payload['targetId'] ?? null);
    if ($targetId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz hedef.'], 400);
    }
    if ($targetId === $uid) {
        json_response(['status' => 'error', 'message' => 'Kendinizi engelleyemezsiniz.'], 400);
    }
    $chk = $pdo->prepare('SELECT 1 FROM users WHERE id = :id');
    $chk->execute([':id' => $targetId]);
    if (!$chk->fetchColumn()) {
        json_response(['status' => 'error', 'message' => 'Kullanıcı bulunamadı.'], 404);
    }
    $pdo->beginTransaction();
    try {
        if ($action === 'block') {
            $w = $pdo->prepare('INSERT IGNORE INTO user_blocks (blocker_user_id, blocked_user_id) VALUES (:me, :t)');
            $w->execute([':me' => $uid, ':t' => $targetId]);
            // Blocking ends the relationship: no follows in either direction.
            remove_follows_between($pdo, $uid, $targetId);
            // A block also ends close-friends access both ways.
            $pdo->prepare('DELETE FROM close_friends WHERE (owner_user_id = :a AND friend_user_id = :b)
                 OR (owner_user_id = :b2 AND friend_user_id = :a2)')
                ->execute([':a' => $uid, ':b' => $targetId, ':b2' => $targetId, ':a2' => $uid]);
        } else {
            $w = $pdo->prepare('DELETE FROM user_blocks WHERE blocker_user_id = :me AND blocked_user_id = :t');
            $w->execute([':me' => $uid, ':t' => $targetId]);
        }
        $changed = $w->rowCount() === 1;
        $pdo->commit();
    } catch (Throwable $ex) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $ex;
    }
    if ($changed) {
        log_security_audit($action === 'block' ? 'USER_BLOCKED' : 'USER_UNBLOCKED', 'USER', (string)$targetId);
    }
    json_response(['status' => 'ok', 'action' => $action, 'targetId' => $targetId, 'on' => $action === 'block']);
}

if ($action === 'delete_post' || $action === 'update_post') {
    enforce_waf_rate_limit('social_own_post', 60, 60);
    $postId = social_id($payload['postId'] ?? null);
    $row    = null;
    if ($postId !== null) {
        $q = $pdo->prepare('SELECT author_user_id, moderation_state FROM talent_posts WHERE id = :id');
        $q->execute([':id' => $postId]);
        $row = $q->fetch();
    }
    // Same answer for "missing", "not yours" and "already moderated".
    if (!post_owner_can_modify($row, $uid)) {
        json_response(['status' => 'error', 'message' => 'Paylaşım bulunamadı.'], 404);
    }
    if ($action === 'delete_post') {
        // Soft delete: the row and the file stay for the retention window
        // (deleted_at drives the purge job); every reader filters on VISIBLE.
        $pdo->prepare('UPDATE talent_posts SET moderation_state = "DELETED", deleted_at = UTC_TIMESTAMP()
             WHERE id = :id AND author_user_id = :u AND moderation_state = "VISIBLE"')
            ->execute([':id' => $postId, ':u' => $uid]);
        // Its public files stop answering at their old URLs (kept privately).
        quarantine_uploads(post_media_paths($pdo, (int)$postId));
        log_security_audit('TALENT_POST_DELETED', 'TALENT_POST', (string)$postId);
        json_response(['status' => 'ok', 'postId' => $postId]);
    }
    try {
        $fields = validate_post_update($payload);
    } catch (InvalidArgumentException $ex) {
        json_response(['status' => 'error', 'message' => $ex->getMessage()], 400);
    }
    $pdo->prepare('UPDATE talent_posts
         SET skill_title = :t, description = :d, starting_price_kurus = :p
         WHERE id = :id AND author_user_id = :u AND moderation_state = "VISIBLE"')
        ->execute([
            ':t'  => $fields['skill_title'],
            ':d'  => $fields['description'],
            ':p'  => $fields['starting_price_kurus'],
            ':id' => $postId,
            ':u'  => $uid,
        ]);
    // Edits re-derive hashtags; mentions notify only when a post is created.
    sync_post_hashtags($pdo, $postId, $fields['skill_title'] . ' ' . $fields['description']);
    log_security_audit('TALENT_POST_UPDATED', 'TALENT_POST', (string)$postId);
    $sel = $pdo->prepare('SELECT ' . SOCIAL_POST_COLUMNS . hls_columns_sql('p.') . ' FROM talent_posts p WHERE p.id = :id');
    $sel->execute([':id' => $postId]);
    $updated = $sel->fetch();
    json_response(['status' => 'ok', 'post' => $updated ? social_posts($pdo, [$updated])[0] : null]);
}

json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
