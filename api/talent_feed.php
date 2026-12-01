<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/video-upload.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/feed.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/photo-posts.php';

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

if ($method === 'GET') {
    $cluster = trim((string)($_GET['cluster'] ?? ''));
    $viewer  = (int)($_SESSION['user_id'] ?? 0);
    $scope   = feed_scope((string)($_GET['scope'] ?? ''));
    $offset  = feed_cursor_offset((string)($_GET['cursor'] ?? ''));
    $rawTag  = trim((string)($_GET['tag'] ?? ''));
    $tag     = $rawTag === '' ? '' : normalize_hashtag($rawTag);

    if ($scope === null || $offset === null || $tag === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz akış isteği.'], 400);
    }
    if ($scope === 'following' && $viewer <= 0) {
        json_response(['status' => 'error', 'errorCode' => 'LOGIN_REQUIRED', 'message' => 'Takip akışı için giriş yapın.'], 401);
    }

    $sql    = 'SELECT id, pro_user_id, pro_handle, cluster_code, skill_title, description,
                      starting_price_kurus, media_type, video_filename, poster_filename, likes_count, views_count, work_requests_count, trending_score, created_at
               FROM talent_posts
               WHERE moderation_state = "VISIBLE" AND ' . suspended_author_filter_sql('pro_user_id');
    $params = [];

    if ($cluster !== '') {
        $sql .= ' AND cluster_code = :cluster';
        $params[':cluster'] = $cluster;
    }
    // Signed-in viewers never see pros they blocked or who blocked them.
    if ($viewer > 0) {
        $sql .= ' AND ' . blocked_filter_sql('pro_user_id', ':me');
        $params[':me'] = $viewer;
    }
    // Hashtag page: posts carrying #tag (talent_post_hashtags).
    if ($tag !== '') {
        $sql .= ' AND EXISTS (SELECT 1 FROM talent_post_hashtags th
                              WHERE th.talent_post_id = talent_posts.id AND th.tag = :tag)';
        $params[':tag'] = $tag;
    }
    if ($scope === 'following') {
        $sql .= ' AND ' . feed_following_filter_sql(':fol');
        $params[':fol'] = $viewer;
    }

    // One extra row tells whether another page exists. Both are validated ints.
    $sql .= feed_order_sql($scope) . ' LIMIT ' . (FEED_PAGE_SIZE + 1) . ' OFFSET ' . $offset;
    $stmt = db()->prepare($sql);
    $stmt->execute($params);
    $rows       = $stmt->fetchAll();
    $nextCursor = feed_next_cursor($offset, count($rows));
    $rows       = array_slice($rows, 0, FEED_PAGE_SIZE);

    $talents = [];
    $rank    = $offset + 1;
    foreach ($rows as $row) {
        $talents[] = [
            'id'                => (int)$row['id'],
            'proUserId'         => (int)$row['pro_user_id'],
            'proHandle'         => '@' . e(ltrim((string)$row['pro_handle'], '@')),
            'clusterCode'       => e((string)$row['cluster_code']),
            'skillTitle'        => e((string)$row['skill_title']),
            'description'       => e((string)$row['description']),
            'startingPriceTl'   => round(((int)$row['starting_price_kurus']) / 100, 2),
            'videoUrl'          => showcase_video_url($row['video_filename'] !== null ? (string)$row['video_filename'] : null),
            'posterUrl'         => showcase_poster_url($row['poster_filename'] !== null ? (string)$row['poster_filename'] : null),
            'likesCount'        => (int)$row['likes_count'],
            'viewsCount'        => (int)$row['views_count'],
            'workRequestsCount' => (int)$row['work_requests_count'],
            'trendingScore'     => (int)$row['trending_score'],
            'trendingRank'      => $rank,
            'isFeaturedTop'     => $scope === 'foryou' && $rank === 1,
        ];
        $rank++;
    }

    $types = [];
    foreach ($rows as $row) {
        $types[(int)$row['id']] = (string)$row['media_type'];
    }
    $talents = with_post_photos(db(), $talents, $types);
    json_response(['status' => 'ok', 'talents' => $talents, 'nextCursor' => $nextCursor]);
}

if ($method !== 'POST') {
    json_response(['status' => 'error', 'message' => 'Desteklenmeyen HTTP metodu.'], 405);
}

$payload = read_json_body();
require_valid_csrf($payload);

$action = trim((string)($payload['action'] ?? 'share_talent'));

if ($action === 'share_talent') {
    $user        = require_authenticated_user(['MASTER', 'CUSTOMER', 'ADMIN']);
    $skillTitle  = trim((string)($payload['skillTitle'] ?? ''));
    $description = trim((string)($payload['description'] ?? ''));
    $clusterCode = trim((string)($payload['clusterCode'] ?? 'HOME_TECH'));
    $priceTl     = max(0.0, (float)($payload['startingPriceTl'] ?? 750));
    $priceKurus  = (int)round($priceTl * 100);
    $handle      = preg_replace('/[^a-z0-9_]/', '', strtolower(trim((string)($payload['proHandle'] ?? ('uzman_' . $user['id'])))));

    if (mb_strlen($skillTitle) < 4) {
        json_response(['status' => 'error', 'message' => 'Yetenek başlığı en az 4 karakter olmalıdır.'], 400);
    }

    $stmt = db()->prepare(
        'INSERT INTO talent_posts (
            pro_user_id, pro_handle, cluster_code, skill_title, description,
            starting_price_kurus, likes_count, work_requests_count, trending_score, created_at
         ) VALUES (
            :uid, :handle, :cluster, :title, :desc,
            :price, 1, 0, 150, NOW()
         )'
    );
    $stmt->execute([
        ':uid'     => $user['id'],
        ':handle'  => mb_substr($handle !== '' ? $handle : ('uzman_' . $user['id']), 0, 64),
        ':cluster' => mb_substr($clusterCode, 0, 40),
        ':title'   => mb_substr($skillTitle, 0, 180),
        ':desc'    => mb_substr($description, 0, 1500),
        ':price'   => $priceKurus,
    ]);

    $newId = (int)db()->lastInsertId();
    after_post_created(db(), $newId, (int)$user['id'], (string)($user['full_name'] ?? ''), $handle !== '' ? $handle : ('uzman_' . $user['id']), $skillTitle . ' ' . $description);
    log_security_audit('TALENT_SHARED', 'TALENT_POST', (string)$newId);

    json_response([
        'status'  => 'ok',
        'id'      => $newId,
        'message' => 'Yetenek paylaşımınız vitrine eklendi! Beğeni aldıkça üst sıralara yükselecek.',
    ], 201);
}

if ($action === 'record_view') {
    // Guests count too (per session), so no login; CSRF above still applies.
    enforce_waf_rate_limit('talent_view', FEED_VIEW_RATE_PER_MIN, 60);
    $postId = social_id($payload['talentPostId'] ?? null);
    if ($postId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz video.'], 400);
    }
    $viewer = (int)($_SESSION['user_id'] ?? 0);
    $key    = feed_view_key($viewer, session_id());
    if ($key === null) {
        json_response(['status' => 'ok', 'counted' => false]);
    }

    // First view of the day by this viewer counts; own videos never do.
    // The counter moves only when the dedupe row was actually inserted.
    $pdo = db();
    $pdo->beginTransaction();
    $ins = $pdo->prepare(
        'INSERT IGNORE INTO talent_post_views (talent_post_id, viewer_key, view_date, viewer_user_id)
         SELECT id, :k, UTC_DATE(), :u FROM talent_posts
         WHERE id = :id AND moderation_state = "VISIBLE" AND pro_user_id <> :self'
    );
    $ins->execute([':k' => $key, ':u' => $viewer > 0 ? $viewer : null, ':id' => $postId, ':self' => $viewer]);
    $counted = $ins->rowCount() === 1;
    if ($counted) {
        $pdo->prepare('UPDATE talent_posts SET views_count = views_count + 1 WHERE id = :id')
            ->execute([':id' => $postId]);
    }
    $pdo->commit();

    json_response(['status' => 'ok', 'counted' => $counted]);
}

if ($action === 'like_talent') {
    $user         = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
    $talentPostId = (int)($payload['talentPostId'] ?? 0);

    if ($talentPostId <= 0) {
        json_response(['status' => 'error', 'message' => 'Geçersiz yetenek paylaşımı.'], 400);
    }

    // One like per user: previously every request added a like, so a single
    // account could push any post up the trending list. Counter moves only
    // when talent_likes actually gained a row (see api/social.php).
    $pdo = db();
    $pdo->beginTransaction();
    $ins = $pdo->prepare(
        'INSERT IGNORE INTO talent_likes (user_id, talent_post_id)
         SELECT :u, id FROM talent_posts WHERE id = :id AND moderation_state = "VISIBLE"'
    );
    $ins->execute([':u' => $user['id'], ':id' => $talentPostId]);
    if ($ins->rowCount() === 1) {
        $pdo->prepare(
            'UPDATE talent_posts
             SET likes_count = likes_count + 1,
                 trending_score = trending_score + 2
             WHERE id = :id'
        )->execute([':id' => $talentPostId]);
    }
    $pdo->commit();

    json_response([
        'status'       => 'ok',
        'talentPostId' => $talentPostId,
        'message'      => 'Beğeniniz kaydedildi ve yetenek öne çıkarıldı.',
    ]);
}

if ($action === 'work_with_you') {
    $user              = require_authenticated_user(['CUSTOMER', 'ADMIN']);
    $talentPostId      = (int)($payload['talentPostId'] ?? 0);
    $offeredBudgetTl   = max(0.0, (float)($payload['offeredBudgetTl'] ?? 0));
    $customerNote      = trim((string)($payload['customerNote'] ?? ''));
    $preferredSchedule = trim((string)($payload['preferredSchedule'] ?? 'En Kısa Sürede'));

    $budgetKurus = (int)round($offeredBudgetTl * 100);
    if ($talentPostId <= 0 || $budgetKurus <= 0) {
        json_response(['status' => 'error', 'message' => 'Lütfen geçerli bir yetenek ilanı ve bütçe giriniz.'], 400);
    }

    $pdo = db();
    $pdo->beginTransaction();

    try {
        $postStmt = $pdo->prepare('SELECT id, pro_user_id FROM talent_posts WHERE id = :id LIMIT 1 FOR UPDATE');
        $postStmt->execute([':id' => $talentPostId]);
        $post = $postStmt->fetch();

        if (!$post) {
            throw new RuntimeException('Yetenek ilanı bulunamadı.');
        }

        $feeKurus   = (int)round(($budgetKurus * 1200) / 10000);
        $shareKurus = $budgetKurus - $feeKurus;
        $reqCode    = 'HIRE-' . date('Ymd') . '-' . random_int(10000, 99999);

        $insStmt = $pdo->prepare(
            'INSERT INTO direct_hire_requests (
                request_code, talent_post_id, customer_user_id, pro_user_id,
                offered_budget_kurus, pro_net_share_kurus, platform_fee_kurus,
                customer_note, preferred_schedule, status, created_at
             ) VALUES (
                :code, :tid, :cid, :pid,
                :budget, :share, :fee,
                :note, :sched, "SENT", NOW()
             )'
        );
        $insStmt->execute([
            ':code'   => $reqCode,
            ':tid'    => $talentPostId,
            ':cid'    => $user['id'],
            ':pid'    => (int)$post['pro_user_id'],
            ':budget' => $budgetKurus,
            ':share'  => $shareKurus,
            ':fee'    => $feeKurus,
            ':note'   => mb_substr($customerNote, 0, 1500),
            ':sched'  => mb_substr($preferredSchedule, 0, 120),
        ]);

        // Boost trending score by +18 on every direct work request
        $boostStmt = $pdo->prepare(
            'UPDATE talent_posts
             SET work_requests_count = work_requests_count + 1,
                 trending_score = trending_score + 18
             WHERE id = :id'
        );
        $boostStmt->execute([':id' => $talentPostId]);

        $pdo->commit();

        log_security_audit('DIRECT_WORK_WITH_YOU_SENT', 'DIRECT_HIRE', $reqCode, [
            'talent_post_id' => $talentPostId,
            'budget_kurus'   => $budgetKurus,
        ]);

        json_response([
            'status'          => 'ok',
            'requestCode'     => e($reqCode),
            'offeredBudgetTl' => round($budgetKurus / 100, 2),
            'proNetShareTl'   => round($shareKurus / 100, 2),
            'platformFeeTl'   => round($feeKurus / 100, 2),
            'message'         => '🤝 "Seninle Çalışmak İstiyorum" talebiniz uzmana anında iletildi!',
        ], 201);
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        json_response(['status' => 'error', 'message' => e($e->getMessage())], 409);
    }
}

json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
