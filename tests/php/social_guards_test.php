<?php
declare(strict_types=1);

// Run: php tests/php/social_guards_test.php   (exit code 1 on failure)
// Guards added for docs/EKSIKLER.md §1.2 / §1.4 / §1.6 (no DB: pure
// helpers + endpoint wiring read from the source).

require_once __DIR__ . '/../../includes/social.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// Mentions: "@ali.usta" is one token (the app links it that way), never "ali".
check('dotted mention does not hit a shorter handle', extract_mentions('selam @ali.usta nasılsın') === []);
check('plain mention still works', extract_mentions('selam @ali_usta') === ['ali_usta']);
check('trailing dot is punctuation', extract_mentions('teşekkürler @ayse.') === ['ayse']);
check('e-mail is not a mention', extract_mentions('yaz: mail@site.com') === []);

$social = (string)file_get_contents(__DIR__ . '/../../api/social.php');
check('like/save refuse a blocked pair', str_contains($social, "'Bu içerikle etkileşim kuramazsınız.'"));
check('follow checks the account is not suspended or closed', str_contains($social, 'FROM users WHERE id = :id AND is_suspended = 0 AND is_active = 1 AND deleted_at IS NULL'));
check('follow notification at most once a day per follower', str_contains($social, "notif_type = 'NEW_FOLLOWER'") && str_contains($social, 'INTERVAL 1 DAY'));
check('post owner may delete comments under their post', str_contains($social, "(int)\$row['author_user_id'] === \$uid"));
check('comments query hides comments under deleted posts', str_contains($social, 'JOIN talent_posts tp ON tp.id = c.talent_post_id AND tp.moderation_state = "VISIBLE"'));
check('profile returns avatarUrl, exact post aggregates, completedJobsCount and hides blocked posts',
    str_contains($social, 'u.avatar_path, u.is_verified_master')
    && str_contains($social, "'avatarUrl'           => avatar_public_url(")
    && str_contains($social, 'COALESCE(SUM(likes_count), 0) AS likes_total')
    && str_contains($social, 'escrow_status = "CUSTOMER_APPROVED_RELEASED"')
    && str_contains($social, 'if (!$isBlocked) {'));

$verify = (string)file_get_contents(__DIR__ . '/../../api/verify_otp.php');
check('a verified phone signs in its owner even over another session', str_contains($verify, "'OTP_ACCOUNT_SWITCHED'") && str_contains($verify, "\$sameUser = \$existing && (int)\$existing['id'] === \$sessionUser;"));
check('the old session data is dropped on switch', str_contains($verify, "\$_SESSION = ['_session_initialized_at' => time()];") && !str_contains($verify, '_otp_verified_phone'));

$send = (string)file_get_contents(__DIR__ . '/../../api/send_otp.php');
check('phone rate limit fails closed', str_contains($send, "'OTP_TEMPORARILY_UNAVAILABLE'") && !str_contains($send, '$phoneHits = 1;'));

$photo = (string)file_get_contents(__DIR__ . '/../../api/talent_photo_upload.php');
check('photo post: retry key returns the existing post', str_contains($photo, 'client_request_id = :r') && str_contains($photo, "'duplicate' => true"));
check('photo post: key validated', str_contains($photo, "preg_match('/^[A-Za-z0-9_-]{8,64}\$/', \$clientRequestId)"));
$mig = (string)file_get_contents(__DIR__ . '/../../database/migrations/2026_12_18_photo_post_idempotency.sql');
check('migration adds the unique key', str_contains($mig, 'uq_talent_client_request (pro_user_id, client_request_id)'));
check('schema.sql has it too', str_contains((string)file_get_contents(__DIR__ . '/../../database/schema.sql'), 'uq_talent_client_request'));

$video = (string)file_get_contents(__DIR__ . '/../../api/talent_video_upload.php');
check('a clip deleted by its owner can be shared again', str_contains($video, "\$existing['moderation_state'] === 'DELETED'") && str_contains($video, 'TALENT_POST_PURGED_FOR_REUPLOAD'));

$vu = (string)file_get_contents(__DIR__ . '/../../includes/video-upload.php');
check('poster and trim runs have a timeout', str_contains($vu, 'with_timeout(ffmpeg_poster_command(') && str_contains($vu, 'with_timeout(ffmpeg_trim_command('));

$feed = (string)file_get_contents(__DIR__ . '/../../api/talent_feed.php');
check('work_with_you is retired', str_contains($feed, "'ENDPOINT_RETIRED'") && !str_contains($feed, 'INSERT INTO direct_hire_requests'));
check('feed carries author name, city, rating, badge, comment count', str_contains($feed, "'proName'") && str_contains($feed, "'verifiedKyc'") && str_contains($feed, "'commentsCount'"));
check('feed skips text-only rows', str_contains($feed, 'talent_posts.video_filename IS NOT NULL OR talent_posts.media_type = "PHOTO"'));

$socialInc = (string)file_get_contents(__DIR__ . '/../../includes/social.php');
check('notify_mentions checks both users.handle and pro_social_profiles.handle',
    str_contains($socialInc, 'FROM users u')
    && str_contains($socialInc, 'LEFT JOIN pro_social_profiles sp ON sp.user_id = u.id')
    && str_contains($socialInc, 'WHERE (u.handle IN ($in) OR sp.handle IN ($in))'));

exit($failures === 0 ? 0 : 1);
