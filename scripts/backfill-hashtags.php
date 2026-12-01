<?php
declare(strict_types=1);

/**
 * Fill talent_post_hashtags for posts written before hashtags existed.
 *
 *   php scripts/backfill-hashtags.php [--dry-run]
 *
 * Safe to re-run: each post's tags are rewritten from its current text.
 * Sends no notifications (mentions in old posts stay silent).
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit("CLI only\n");
}

require_once __DIR__ . '/../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../includes/social.php';

$dryRun = in_array('--dry-run', array_slice($argv, 1), true);
$pdo    = db();
$rows   = $pdo->query('SELECT id, skill_title, description FROM talent_posts WHERE moderation_state = "VISIBLE"');
$posts  = 0;
$tags   = 0;
foreach ($rows as $r) {
    $text  = (string)$r['skill_title'] . ' ' . (string)$r['description'];
    $found = extract_hashtags($text);
    if ($found === []) {
        continue;
    }
    $posts++;
    $tags += count($found);
    if (!$dryRun) {
        sync_post_hashtags($pdo, (int)$r['id'], $text);
    }
}
echo ($dryRun ? '[dry-run] ' : '') . "$posts post, $tags etiket" . PHP_EOL;
