<?php
declare(strict_types=1);

// Run: php tests/php/dm_reactions_replies_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/messaging.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// dm_reaction_ok
check('allowed emoji', dm_reaction_ok('❤️') && dm_reaction_ok('🙏'));
check('other emoji rejected', !dm_reaction_ok('🍕'));
check('text rejected', !dm_reaction_ok('<b>x</b>') && !dm_reaction_ok(null) && !dm_reaction_ok(1));

// dm_reaction_summary
$sum = dm_reaction_summary([
    ['message_id' => 5, 'user_id' => 1, 'emoji' => '👍'],
    ['message_id' => 5, 'user_id' => 2, 'emoji' => '❤️'],
    ['message_id' => 5, 'user_id' => 3, 'emoji' => '❤️'],
    ['message_id' => 6, 'user_id' => 2, 'emoji' => '😂'],
    ['message_id' => 6, 'user_id' => 9, 'emoji' => '🍕'],
], 2);
check('grouped per message in the fixed order', array_column($sum[5], 'emoji') === ['❤️', '👍']);
check('counts', $sum[5][0]['count'] === 2 && $sum[5][1]['count'] === 1);
check('mine is the viewer\'s own', $sum[5][0]['mine'] === true && $sum[5][1]['mine'] === false);
check('unknown emoji from the DB never leaves', array_column($sum[6], 'emoji') === ['😂']);
check('no reactions: no entry', !isset($sum[7]));

// dm_send_body
check('photo without caption gets the placeholder', dm_send_body('  ', 'PHOTO') === USTANOMI_DM_PHOTO_PREVIEW);
check('photo caption kept', dm_send_body('Kaçak burada', 'PHOTO') === 'Kaçak burada');
$threw = false;
try {
    dm_send_body('', 'TEXT');
} catch (InvalidArgumentException $e) {
    $threw = true;
}
check('empty text message still rejected', $threw);

// dm_media_url
check('own file name gives the access-checked URL', str_ends_with((string)dm_media_url(str_repeat('c', 32) . '.jpg'), '/api/media.php?dm=' . str_repeat('c', 32) . '.jpg'));
check('traversal / other names rejected', dm_media_url('../x.jpg') === null && dm_media_url(str_repeat('c', 32) . '.php') === null && dm_media_url(null) === null);

// Endpoint wiring (read the sources)
$src   = (string)file_get_contents(__DIR__ . '/../../api/dm_chat_escrow.php');
$react = substr($src, (int)strpos($src, "\$action === 'react'"), 1600);
check('react is rate limited', str_contains($react, "enforce_waf_rate_limit('dm_react'"));
check('react checks the emoji', str_contains($react, 'dm_reaction_ok($emoji)'));
check('react: participants only, uniform 404', str_contains($react, '!in_array($uid, $parts, true)') && str_contains($react, "'Mesaj bulunamadı.'], 404"));
check('one reaction per person (upsert)', str_contains($react, 'ON DUPLICATE KEY UPDATE emoji'));
check('reply must be in the same thread', str_contains($src, 'WHERE id = :id AND thread_code = :t AND moderation_state = "VISIBLE"'));
check('photo token: own, unsent upload only', str_contains($src, 'uploader_user_id = :u AND message_id IS NULL'));
check('token is consumed', str_contains($src, 'UPDATE dm_media_uploads SET message_id = :m'));
check('reply quote of a removed message is hidden', str_contains($src, "'Mesaj kaldırıldı'"));
check('blocks still apply before any of it', strpos($src, 'is_blocked_between($pdo, $uid, $recipientId)') < strpos($src, '$replyTo = null;'));
$up = (string)file_get_contents(__DIR__ . '/../../api/dm_media_upload.php');
check('upload: CSRF, rate limit, login', str_contains($up, 'require_valid_csrf($_POST)') && str_contains($up, "enforce_waf_rate_limit('dm_media_upload'") && str_contains($up, 'require_authenticated_user('));
check('upload: validated and re-encoded', str_contains($up, 'avatar_reencode(validate_uploaded_photo($files[0], 0), USTANOMI_PHOTO_MAX_SIDE)'));
check('upload: owner recorded', str_contains($up, 'INSERT INTO dm_media_uploads (filename, uploader_user_id)'));
$del = (string)file_get_contents(__DIR__ . '/../../includes/account-deletion.php');
check('account deletion drops own chat photos and reactions', str_contains($del, 'media_filename = NULL WHERE sender_user_id = :uid') && str_contains($del, 'DELETE FROM dm_message_reactions WHERE user_id = :uid'));

exit($failures === 0 ? 0 : 1);
