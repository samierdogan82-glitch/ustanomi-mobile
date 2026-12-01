<?php
declare(strict_types=1);

// Run: php tests/php/hashtags_mentions_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/social.php';
require_once __DIR__ . '/../../includes/notifications.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// normalize_hashtag: Turkish-aware
check('lowercases ASCII', normalize_hashtag('#Boya') === 'boya');
check('İ becomes i', normalize_hashtag('İzolasyon') === 'izolasyon');
check('I becomes ı', normalize_hashtag('IŞIK') === 'ışık');
check('keeps Turkish letters', normalize_hashtag('#çatıyalıtımı') === 'çatıyalıtımı');
check('digits and _ allowed', normalize_hashtag('#is_2026') === 'is_2026');
check('one char is too short', normalize_hashtag('#a') === null);
check('punctuation rejected', normalize_hashtag("#boya'; DROP") === null);
check('over 50 chars rejected', normalize_hashtag('#' . str_repeat('a', 51)) === null);

// extract_hashtags
check('finds tags in order, distinct', extract_hashtags('Salon #Boya bitti #boya #İzmir') === ['boya', 'izmir']);
check('stops at punctuation', extract_hashtags('#tesisat, #kombi!') === ['tesisat', 'kombi']);
check('a#b is not a tag', extract_hashtags('a#b c') === []);
check('HTML entity is not a tag', extract_hashtags('&#39;x') === []);
$many = implode(' ', array_map(static fn(int $i): string => "#t$i", range(1, 20)));
check('capped at SOCIAL_MAX_HASHTAGS', count(extract_hashtags($many)) === SOCIAL_MAX_HASHTAGS);

// extract_mentions
check('finds handles, distinct, lowercased', extract_mentions('Teşekkürler @Ali_Usta ve @ali_usta, @ayse') === ['ali_usta', 'ayse']);
check('e-mail is not a mention', extract_mentions('yaz: usta@site.com') === []);
check('one char is too short', extract_mentions('@a') === []);
$at = implode(' ', array_map(static fn(int $i): string => "@kisi$i", range(1, 9)));
check('capped at SOCIAL_MAX_MENTIONS', count(extract_mentions($at)) === SOCIAL_MAX_MENTIONS);

// MENTION is storable and mutable
check('MENTION is a storable type', in_array('MENTION', USTANOMI_NOTIF_TYPES, true));
check('MENTION can be muted', in_array('MENTION', USTANOMI_NOTIF_MUTABLE, true));

// Wiring (no DB here: read the sources)
$feed = (string)file_get_contents(__DIR__ . '/../../api/talent_feed.php');
check('feed tag goes through normalize_hashtag', str_contains($feed, "normalize_hashtag(\$rawTag)"));
check('feed filters on talent_post_hashtags with a bound tag', str_contains($feed, 'th.tag = :tag') && str_contains($feed, "\$params[':tag'] = \$tag"));
check('invalid tag is a 400', str_contains($feed, '$tag === null'));
check('share_talent indexes tags + mentions', str_contains($feed, 'after_post_created('));
$up = (string)file_get_contents(__DIR__ . '/../../api/talent_video_upload.php');
check('video upload indexes tags + mentions', str_contains($up, 'after_post_created('));
$soc = (string)file_get_contents(__DIR__ . '/../../api/social.php');
check('post edit re-derives tags', str_contains($soc, 'sync_post_hashtags($pdo, $postId'));
check('comments notify mentions', str_contains($soc, "notify_mentions(\$pdo, \$uid"));
$lib = (string)file_get_contents(__DIR__ . '/../../includes/social.php');
check('mentions skip the author and blocks', str_contains($lib, '$uid === $authorId || is_blocked_between'));
check('mentions skip suspended / deleted pros', str_contains($lib, 'u.is_suspended = 0 AND u.is_active = 1'));

exit($failures === 0 ? 0 : 1);
