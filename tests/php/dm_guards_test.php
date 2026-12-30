<?php
declare(strict_types=1);

// Run: php tests/php/dm_guards_test.php   (exit code 1 on failure)
// docs/EKSIKLER.md §1.10 server guards, read from the source (no DB).

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$dm = (string)file_get_contents(__DIR__ . '/../../api/dm_chat_escrow.php');
check('thread history pages with beforeId and reports hasMore', str_contains($dm, "\$beforeId = max(0, (int)(\$_GET['beforeId'] ?? 0));") && str_contains($dm, "'hasMore'         => \$hasMore,") && str_contains($dm, 'ORDER BY m.id DESC LIMIT 101'));
check('inbox lists 100 threads', str_contains($dm, "ORDER BY m.id DESC LIMIT 100'"));
check('a blocked pair cannot open the thread by link', str_contains($dm, "'Bu sohbet kullanılamıyor.'"));
check('read marker never beyond the newest message', str_contains($dm, 'COALESCE(MAX(id), 0) FROM dm_messages WHERE thread_code = :t'));
check('proforma amount is capped', str_contains($dm, 'Teklif tutarı en fazla 10.000.000 TL olabilir.'));
check('message, media link and read marker are one transaction', strpos($dm, '$pdo->beginTransaction();') < strpos($dm, "'INSERT INTO dm_messages (") && strpos($dm, '$pdo->commit();') > strpos($dm, 'INSERT INTO dm_thread_reads'));
check('one unread NEW_MESSAGE notification per conversation', str_contains($dm, "notif_type = 'NEW_MESSAGE' AND deep_link = :l AND is_read = 0"));

exit($failures === 0 ? 0 : 1);
