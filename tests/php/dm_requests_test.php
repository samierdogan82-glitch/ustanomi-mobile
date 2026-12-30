<?php
declare(strict_types=1);

// Run: php tests/php/dm_requests_test.php   (exit code 1 on failure)
// The facts query is run on pdo_sqlite when available.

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

$none = ['iWrote' => false, 'iFollow' => false, 'hasDeal' => false, 'accepted' => false, 'meIsPro' => false, 'otherIsPro' => false];

// dm_is_request
check('stranger to a customer: request', dm_is_request($none));
check('stranger pro to a customer: request', dm_is_request(['otherIsPro' => true] + $none));
check('customer to a pro: main box (a lead)', !dm_is_request(['meIsPro' => true] + $none));
check('pro to a pro: request', dm_is_request(['meIsPro' => true, 'otherIsPro' => true] + $none));
check('I wrote in it: main', !dm_is_request(['iWrote' => true] + $none));
check('I follow them: main', !dm_is_request(['iFollow' => true] + $none));
check('a job / lead / offer between us: main', !dm_is_request(['hasDeal' => true] + $none));
check('accepted: main', !dm_is_request(['accepted' => true] + $none));

// dm_declined_hidden
check('declined, nothing new: hidden', dm_declined_hidden('DECLINED', 10, 10));
check('declined, then a new message: back', !dm_declined_hidden('DECLINED', 10, 11));
check('not declined: shown', !dm_declined_hidden(null, 0, 5) && !dm_declined_hidden('ACCEPTED', 10, 10));

// dm_request_facts on real rows (sqlite stands in for MySQL)
if (extension_loaded('pdo_sqlite')) {
    $pdo = new PDO('sqlite::memory:');
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->exec('CREATE TABLE dm_messages (id INTEGER, thread_code TEXT, sender_user_id INT, recipient_user_id INT)');
    $pdo->exec('CREATE TABLE pro_follows (follower_user_id INT, target_user_id INT)');
    $pdo->exec('CREATE TABLE dm_thread_states (user_id INT, thread_code TEXT, state TEXT, message_id INT)');
    $pdo->exec('CREATE TABLE service_requests (customer_id INT, master_id INT)');
    $pdo->exec('CREATE TABLE leads (id INT, owner_customer_id INT, assigned_pro_user_id INT, target_pro_user_id INT)');
    $pdo->exec('CREATE TABLE pro_offers (lead_id INT, pro_user_id INT)');
    $me = 1;
    // 2: I wrote to them. 3: I follow them. 4: job (service_requests).
    // 5: their offer on my lead. 6: my lead targets them. 7: accepted. 8: nothing.
    $pdo->exec("INSERT INTO dm_messages VALUES (1, 'DM-1-2', 1, 2)");
    $pdo->exec('INSERT INTO pro_follows VALUES (1, 3)');
    $pdo->exec('INSERT INTO service_requests VALUES (1, 4)');
    $pdo->exec('INSERT INTO leads VALUES (10, 1, NULL, NULL), (11, 1, NULL, 6)');
    $pdo->exec('INSERT INTO pro_offers VALUES (10, 5)');
    $pdo->exec("INSERT INTO dm_thread_states VALUES (1, 'DM-1-7', 'ACCEPTED', 3)");
    $threadOf = [];
    foreach ([2, 3, 4, 5, 6, 7, 8] as $o) {
        $threadOf[$o] = dm_thread_code($me, $o);
    }
    $f = dm_request_facts($pdo, $me, $threadOf);
    check('I wrote: iWrote', $f[2]['iWrote'] && !$f[8]['iWrote']);
    check('I follow: iFollow', $f[3]['iFollow'] && !$f[8]['iFollow']);
    check('job: hasDeal', $f[4]['hasDeal']);
    check('offer on my lead: hasDeal', $f[5]['hasDeal']);
    check('my lead targets them: hasDeal', $f[6]['hasDeal']);
    check('accepted thread: accepted', $f[7]['accepted'] && !$f[8]['accepted']);
    check('a stranger has no facts', $f[8] === ['iWrote' => false, 'iFollow' => false, 'hasDeal' => false, 'accepted' => false]);
    // Same facts from the other side: 4 (master) sees me (customer) as a deal.
    check('deal is seen from both sides', dm_request_facts($pdo, 4, [1 => dm_thread_code(4, 1)])[1]['hasDeal']);
    check('no others: empty', dm_request_facts($pdo, $me, []) === []);
} else {
    echo "SKIPPED: pdo_sqlite not loaded (facts query)\n";
}

// Endpoint wiring
$src = (string)file_get_contents(__DIR__ . '/../../api/dm_chat_escrow.php');
$req = substr($src, (int)strpos($src, "\$action === 'request'"), 1400);
check('request answer: participants only', str_contains($req, '!in_array($uid, $parts, true)'));
check('request answer: accept / decline only', str_contains($req, "['accept', 'decline']"));
check('decline remembers the last message', str_contains($req, 'COALESCE(MAX(id), 0)'));
check('inbox flags requests and hides declined', str_contains($src, "'isRequest'   => \$req") && str_contains($src, 'dm_declined_hidden('));
// The rule moved into dm_badge_unread() (requests and muted threads excluded).
check('badge counts the main box only', str_contains($src, "'totalUnread' => dm_badge_unread(\$threads)")
    && dm_badge_unread([['isRequest' => true, 'muted' => false, 'unread' => 5], ['isRequest' => false, 'muted' => false, 'unread' => 2]]) === 2);
check('thread says whether it is a request', str_contains($src, "'isRequest'       => dm_requests_for("));
check('notification says "mesaj isteği"', str_contains($src, "' sana mesaj isteği gönderdi'"));

exit($failures === 0 ? 0 : 1);
