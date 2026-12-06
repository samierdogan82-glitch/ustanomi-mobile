<?php
declare(strict_types=1);
require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/video-upload.php';
require_once __DIR__ . '/../includes/video-hls.php';
require_once __DIR__ . '/../includes/social.php';
require_once __DIR__ . '/../includes/feed.php';
require_once __DIR__ . '/../includes/feed-rank.php';
require_once __DIR__ . '/../includes/feed-assembly.php';
require_once __DIR__ . '/../includes/notifications.php';
require_once __DIR__ . '/../includes/photo-posts.php';
require_once __DIR__ . '/../includes/post_gifts.php';
require_once __DIR__ . '/../includes/pro-details.php';
require_once __DIR__ . '/../includes/sounds.php';

init_secure_session();
$method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));

if ($method === 'GET') {
    $filters = parse_feed_filters($_GET);
    $cluster = $filters['cluster'];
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

    // The author's name, city, rating and badge ride along so a card never
    // shows "0.0" and no badge; comments are counted here, not on the client.
    $select = 'SELECT talent_posts.id, talent_posts.author_user_id, talent_posts.pro_handle, talent_posts.cluster_code,
                      talent_posts.skill_title, talent_posts.description, talent_posts.starting_price_kurus,
                      talent_posts.media_type, talent_posts.video_filename, talent_posts.poster_filename,
                      talent_posts.likes_count, talent_posts.views_count, talent_posts.work_requests_count,
                      talent_posts.total_gift_coins, talent_posts.trending_score, talent_posts.created_at,
                      talent_posts.comments_count, talent_posts.reposts_count, talent_posts.studio_json,
                      talent_posts.sound_id, talent_posts.part_type, talent_posts.currency_code,
                      u.full_name AS pro_name, u.is_verified_master, COALESCE(sp.city, u.city) AS city, sp.rating_avg,
                      sp.warranty_months, sp.availability_mode, sp.open_hour, sp.close_hour,
                      sp.myk_certified, sp.e_invoice, sp.installment_12, sp.escrow_eligible'
        . hls_columns_sql('talent_posts.');
    $sql    = '
               FROM talent_posts
               JOIN users u ON u.id = talent_posts.author_user_id
               LEFT JOIN pro_social_profiles sp ON sp.user_id = talent_posts.author_user_id
               WHERE talent_posts.moderation_state = "VISIBLE" AND ' . suspended_author_filter_sql('talent_posts.author_user_id')
            // A post needs something to show; text-only rows would be dropped
            // by the app and leave holes (and empty pages) in the feed.
            . ' AND (talent_posts.video_filename IS NOT NULL OR talent_posts.media_type = "PHOTO")';
    $params = [];

    if ($cluster !== '') {
        $sql .= ' AND talent_posts.cluster_code = :cluster';
        $params[':cluster'] = $cluster;
    }
    if ($filters['city'] !== '') {
        $sql .= ' AND COALESCE(sp.city, u.city) = :city';
        $params[':city'] = $filters['city'];
    }
    if ($filters['q'] !== '') {
        $sql .= ' AND (talent_posts.skill_title LIKE :q1 OR talent_posts.description LIKE :q2 OR talent_posts.pro_handle LIKE :q3 OR u.full_name LIKE :q4 OR COALESCE(sp.city, u.city, "") LIKE :q5)';
        $like = '%' . addcslashes($filters['q'], '%_') . '%';
        $params[':q1'] = $like;
        $params[':q2'] = $like;
        $params[':q3'] = $like;
        $params[':q4'] = $like;
        $params[':q5'] = $like;
    }
    if ($filters['partType'] !== '') {
        $sql .= ' AND talent_posts.part_type = :part_type';
        $params[':part_type'] = $filters['partType'];
    }
    if ($filters['minPriceKurus'] !== null) {
        $sql .= ' AND talent_posts.starting_price_kurus >= :min_price';
        $params[':min_price'] = $filters['minPriceKurus'];
    }
    if ($filters['maxPriceKurus'] !== null) {
        $sql .= ' AND talent_posts.starting_price_kurus <= :max_price';
        $params[':max_price'] = $filters['maxPriceKurus'];
    }
    if ($filters['minRating'] !== null) {
        $sql .= ' AND COALESCE(sp.rating_avg, 0) >= :min_rating';
        $params[':min_rating'] = $filters['minRating'];
    }
    if ($filters['currency'] !== '') {
        $sql .= ' AND talent_posts.currency_code = :currency';
        $params[':currency'] = $filters['currency'];
    }
    $nowHour = pro_istanbul_hour(time());
    if ($filters['openNow']) {
        $sql .= ' AND (sp.availability_mode IN ("OPEN", "ON_DUTY_24_7") OR (COALESCE(sp.availability_mode, "AUTO") = "AUTO" AND :now_h1 >= COALESCE(sp.open_hour, 8) AND :now_h2 < COALESCE(sp.close_hour, 20)))';
        $params[':now_h1'] = $nowHour;
        $params[':now_h2'] = $nowHour;
    }
    if ($filters['verifiedOnly']) {
        $sql .= ' AND (u.is_verified_master = 1 OR COALESCE(sp.myk_certified, 0) = 1)';
    }
    if ($filters['eInvoice']) {
        $sql .= ' AND COALESCE(sp.e_invoice, 0) = 1';
    }
    if ($filters['installment12']) {
        $sql .= ' AND COALESCE(sp.installment_12, 0) = 1';
    }
    if ($filters['warranty24m']) {
        $sql .= ' AND COALESCE(sp.warranty_months, 0) >= 24';
    }
    if ($filters['escrowProtected']) {
        $sql .= ' AND COALESCE(sp.escrow_eligible, 1) = 1';
    }
    // Signed-in viewers never see pros they blocked or who blocked them.
    if ($viewer > 0) {
        $sql .= ' AND ' . blocked_filter_sql('talent_posts.author_user_id', ':me');
        $params[':me'] = $viewer;
    }
    // "İlgilenmiyorum": never shown to that viewer again, also when they
    // switched personalisation off (it is their explicit choice, not a guess).
    if ($viewer > 0 && feed_personal_enabled()) {
        $sql .= ' AND ' . feed_not_interested_filter_sql(':ni');
        $params[':ni'] = $viewer;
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
    // Quality ranking (USTANOMI_FEED_RANK=1): refresh stale scores on the
    // first page only, so paging stays stable while someone scrolls.
    $ranked = $scope === 'foryou' && $filters['sort'] === 'popular' && feed_rank_enabled();
    if ($ranked && $offset === 0) {
        feed_rank_refresh_if_stale(db());
    }
    $orderSql = feed_filtered_order_sql($scope, $filters['sort'], 'talent_posts.', $ranked);
    if ($ranked && $viewer > 0 && feed_personal_enabled() && feed_personal_opted_in(db(), $viewer)) {
        // Personal order (includes/feed-assembly.php). The order is built on
        // the first page and kept in the session, so a scroll never sees a
        // post twice because watching it moved it down the list.
        $snapKey = feed_snapshot_key($viewer, $cluster, $tag, $filters['signature']);
        $ids = $offset === 0 ? null : feed_snapshot_ids($_SESSION['feed_snapshot'] ?? null, $snapKey, time());
        if ($ids === null) {
            $cand = db()->prepare('SELECT talent_posts.id, talent_posts.author_user_id AS author, talent_posts.cluster_code AS cluster,
                                          sp.city, talent_posts.rank_score AS score' . $sql
                . feed_order_sql('foryou', 'talent_posts.', true) . ' LIMIT ' . FEED_CANDIDATES);
            $cand->execute($params);
            $candidates = $cand->fetchAll(PDO::FETCH_ASSOC);
            $followed = [];
            $fol = db()->prepare('SELECT target_user_id FROM pro_follows WHERE follower_user_id = :u');
            $fol->execute([':u' => $viewer]);
            foreach ($fol->fetchAll(PDO::FETCH_COLUMN) as $authorId) {
                $followed[(int)$authorId] = true;
            }
            $seen = [];
            if ($candidates !== []) {
                $in = implode(',', array_map(static fn(array $c): int => (int)$c['id'], $candidates));
                $sv = db()->prepare("SELECT DISTINCT talent_post_id FROM talent_post_views WHERE viewer_user_id = :u AND talent_post_id IN ($in)");
                $sv->execute([':u' => $viewer]);
                foreach ($sv->fetchAll(PDO::FETCH_COLUMN) as $postId) {
                    $seen[(int)$postId] = true;
                }
            }
            $ids = feed_assemble($candidates, feed_affinity_for_viewer(db(), $viewer), $followed, $seen);
            $_SESSION['feed_snapshot'] = ['key' => $snapKey, 'ids' => $ids, 'at' => time()];
        }
        $pageIds    = array_slice($ids, $offset, FEED_PAGE_SIZE + 1);
        $nextCursor = feed_next_cursor($offset, count($pageIds));
        $pageIds    = array_slice($pageIds, 0, FEED_PAGE_SIZE);
        $rows       = [];
        if ($pageIds !== []) {
            // Same visibility rules as above: a post hidden since the order
            // was built simply drops out of the page.
            $stmt = db()->prepare($select . $sql . ' AND talent_posts.id IN (' . implode(',', $pageIds) . ')');
            $stmt->execute($params);
            $byId = [];
            foreach ($stmt->fetchAll() as $row) {
                $byId[(int)$row['id']] = $row;
            }
            foreach ($pageIds as $id) {
                if (isset($byId[$id])) {
                    $rows[] = $byId[$id];
                }
            }
        }
    } else {
        $stmt = db()->prepare($select . $sql . $orderSql . ' LIMIT ' . (FEED_PAGE_SIZE + 1) . ' OFFSET ' . $offset);
        $stmt->execute($params);
        $rows       = $stmt->fetchAll();
        $nextCursor = feed_next_cursor($offset, count($rows));
        $rows       = array_slice($rows, 0, FEED_PAGE_SIZE);
    }

    $talents = [];
    $rank    = $offset + 1;
    foreach ($rows as $row) {
        $studioObj  = isset($row['studio_json']) && $row['studio_json'] !== null && $row['studio_json'] !== ''
            ? json_decode((string)$row['studio_json'], true)
            : null;
        $soundTitle = studio_sound_title(isset($row['sound_id']) ? (string)$row['sound_id'] : null);
        $isOpenNow  = pro_open_now(
            (string)($row['availability_mode'] ?? 'AUTO'),
            (int)($row['open_hour'] ?? 8),
            (int)($row['close_hour'] ?? 20),
            $nowHour,
        );
        $talents[] = [
            'id'                => (int)$row['id'],
            'proUserId'         => (int)$row['author_user_id'],
            'proHandle'         => '@' . e(ltrim((string)$row['pro_handle'], '@')),
            'clusterCode'       => e((string)$row['cluster_code']),
            'skillTitle'        => e((string)$row['skill_title']),
            'description'       => e((string)$row['description']),
            'startingPriceTl'   => round(((int)$row['starting_price_kurus']) / 100, 2),
            'currency'          => (string)($row['currency_code'] ?? 'TRY'),
            'partType'          => strtolower((string)($row['part_type'] ?? 'any')),
            'videoUrl'          => showcase_video_url($row['video_filename'] !== null ? (string)$row['video_filename'] : null),
            // Adaptive stream when it is ready; videoUrl stays as the fallback.
            'hlsUrl'            => hls_url_for_row($row),
            'posterUrl'         => showcase_poster_url($row['poster_filename'] !== null ? (string)$row['poster_filename'] : null),
            'proName'           => e((string)($row['pro_name'] ?? '')),
            'city'              => e((string)($row['city'] ?? '')),
            'rating'            => round((float)($row['rating_avg'] ?? 0), 1),
            'verifiedKyc'       => (int)($row['is_verified_master'] ?? 0) === 1,
            'mykCertified'      => (int)($row['myk_certified'] ?? 0) === 1,
            'eInvoice'          => (int)($row['e_invoice'] ?? 0) === 1,
            'installment12'     => (int)($row['installment_12'] ?? 0) === 1,
            'warrantyMonths'    => (int)($row['warranty_months'] ?? 0),
            'escrowEligible'    => (int)($row['escrow_eligible'] ?? 1) === 1,
            'openNow'           => $isOpenNow,
            'commentsCount'     => (int)($row['comments_count'] ?? 0),
            'likesCount'        => (int)$row['likes_count'],
            'repostsCount'      => (int)($row['reposts_count'] ?? 0),
            'soundTitle'        => $soundTitle,
            'studio'            => is_array($studioObj) ? $studioObj : null,
            'viewsCount'        => (int)$row['views_count'],
            'workRequestsCount' => (int)$row['work_requests_count'],
            // Gift level of the post (includes/post_gifts.php); null = not yet.
            'giftLevel'         => post_gift_level((int)$row['likes_count'], (int)$row['work_requests_count'], (int)($row['is_verified_master'] ?? 0) === 1),
            'totalGiftCoins'    => (int)($row['total_gift_coins'] ?? 0),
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
    // The author's own handle; a client-sent proHandle is ignored (K5).
    $handle      = author_handle(db(), (int)$user['id']);
    enforce_waf_rate_limit('share_talent', 10, 3600);

    if (mb_strlen($skillTitle) < 4) {
        json_response(['status' => 'error', 'message' => 'Yetenek başlığı en az 4 karakter olmalıdır.'], 400);
    }

    $stmt = db()->prepare(
        'INSERT INTO talent_posts (
            author_user_id, pro_handle, cluster_code, skill_title, description,
            starting_price_kurus, likes_count, work_requests_count, trending_score, created_at
         ) VALUES (
            :uid, :handle, :cluster, :title, :desc,
            :price, 0, 0, 0, NOW()
         )'
    );
    $stmt->execute([
        ':uid'     => $user['id'],
        ':handle'  => $handle,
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

if ($action === 'not_interested') {
    // "İlgilenmiyorum" (or undo with on:false). Own posts cannot be marked.
    $user = require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
    enforce_waf_rate_limit('not_interested', 60, 600);
    $postId = social_id($payload['talentPostId'] ?? null);
    $on     = $payload['on'] ?? true;
    if ($postId === null || !is_bool($on)) {
        json_response(['status' => 'error', 'message' => 'Geçersiz video.'], 400);
    }
    if (!feed_personal_enabled()) {
        // The table may not exist yet; nothing to store, nothing breaks.
        json_response(['status' => 'ok', 'notInterested' => false, 'stored' => false]);
    }
    $pdo = db();
    if ($on) {
        $pdo->prepare(
            'INSERT IGNORE INTO post_not_interested (user_id, talent_post_id)
             SELECT :u, id FROM talent_posts WHERE id = :id AND moderation_state = "VISIBLE" AND author_user_id <> :self'
        )->execute([':u' => $user['id'], ':id' => $postId, ':self' => $user['id']]);
    } else {
        $pdo->prepare('DELETE FROM post_not_interested WHERE user_id = :u AND talent_post_id = :id')
            ->execute([':u' => $user['id'], ':id' => $postId]);
    }
    // Interests change with it; the next feed request rebuilds both.
    $pdo->prepare('DELETE FROM user_feed_profiles WHERE user_id = :u')->execute([':u' => $user['id']]);
    unset($_SESSION['feed_snapshot']);
    json_response(['status' => 'ok', 'notInterested' => $on, 'stored' => true]);
}

if ($action === 'record_watch') {
    // How long the post stayed on screen. Guests count too (per session).
    enforce_waf_rate_limit('talent_watch', FEED_VIEW_RATE_PER_MIN, 60);
    $postId = social_id($payload['talentPostId'] ?? null);
    $ms     = feed_watch_clamp($payload['watchedMs'] ?? null);
    if ($postId === null) {
        json_response(['status' => 'error', 'message' => 'Geçersiz video.'], 400);
    }
    $viewer = (int)($_SESSION['user_id'] ?? 0);
    $key    = feed_view_key($viewer, session_id());
    if ($ms === null || $key === null || !feed_watch_available(db())) {
        // Too short to be a watch, nobody to key on, or the migration is not applied.
        json_response(['status' => 'ok', 'stored' => false]);
    }
    $result = feed_watch_record(db(), $postId, $key, $viewer, $ms);
    json_response(['status' => 'ok', 'stored' => $result['stored'], 'completed' => $result['completed']]);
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
         WHERE id = :id AND moderation_state = "VISIBLE" AND author_user_id <> :self'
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
    // Retired: it created a direct_hire_requests row outside the lead →
    // offer → checkout → escrow flow, with no rate limit, visibility, block or
    // self-hire check. The app uses /requests/new?proUserId=… instead.
    require_authenticated_user(['CUSTOMER', 'MASTER', 'ADMIN']);
    json_response([
        'status'    => 'error',
        'errorCode' => 'ENDPOINT_RETIRED',
        'message'   => 'Bu işlem artık kullanılmıyor; uzmana talep oluşturarak ulaşabilirsiniz.',
    ], 410);
}

json_response(['status' => 'error', 'message' => 'Bilinmeyen işlem.'], 400);
