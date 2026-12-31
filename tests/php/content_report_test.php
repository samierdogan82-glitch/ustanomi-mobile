<?php
declare(strict_types=1);

// Run: php tests/php/content_report_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/content-report.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

function rejects(array $payload): ?string
{
    try {
        parse_content_report($payload);
        return null;
    } catch (InvalidArgumentException $e) {
        return $e->getMessage();
    }
}

$ok = parse_content_report(['targetType' => 'talent_post', 'targetId' => '42', 'reasonCode' => 'spam', 'details' => "  çok   fazla\nreklam  "]);
check('normalises type, reason and id', $ok['target_type'] === 'TALENT_POST' && $ok['reason_code'] === 'SPAM' && $ok['target_id'] === 42);
check('collapses whitespace in details', $ok['details'] === 'çok fazla reklam');

check('rejects unknown type', rejects(['targetType' => 'ADMIN', 'targetId' => 1]) !== null);
check('accepts DM_MESSAGE', rejects(['targetType' => 'dm_message', 'targetId' => 1, 'reasonCode' => 'SPAM']) === null);
check('accepts JOB_REVIEW', rejects(['targetType' => 'job_review', 'targetId' => 1, 'reasonCode' => 'ABUSE']) === null);
check('rejects LIVE_STREAM (not in app yet)', rejects(['targetType' => 'LIVE_STREAM', 'targetId' => 1]) !== null);
check('rejects zero id', rejects(['targetType' => 'TALENT_POST', 'targetId' => 0]) !== null);
check('rejects non-numeric id', rejects(['targetType' => 'TALENT_POST', 'targetId' => '1 OR 1=1']) !== null);
check('rejects unknown reason', rejects(['targetType' => 'TALENT_POST', 'targetId' => 1, 'reasonCode' => 'DROP']) !== null);
check('OTHER needs details', rejects(['targetType' => 'TALENT_POST', 'targetId' => 1, 'reasonCode' => 'OTHER']) !== null);
check('OTHER with details passes', rejects(['targetType' => 'TALENT_POST', 'targetId' => 1, 'reasonCode' => 'OTHER', 'details' => 'Sahte usta']) === null);

$long = parse_content_report(['targetType' => 'PROFILE', 'targetId' => 7, 'reasonCode' => 'FRAUD', 'details' => str_repeat('a', 900)]);
check('details capped at 500', mb_strlen($long['details']) === 500);

$dm = ['id' => 412, 'sender_user_id' => '7', 'recipient_user_id' => '3'];
check('DM: recipient reports, sender is the owner', dm_report_owner_id($dm, 3) === 7);
check('DM: sender gets own id (caller rejects self-report)', dm_report_owner_id($dm, 7) === 7);
check('DM: third party is treated as not found', dm_report_owner_id($dm, 99) === null);
check('DM: missing row is not found', dm_report_owner_id(false, 3) === null && dm_report_owner_id(null, 3) === null);
check('DM: anonymous reporter is not found', dm_report_owner_id($dm, 0) === null);

check('receipt number', report_number_id('BG-104') === 104);
foreach (['BG-0', 'BG-01', "BG-1\n", 'BG-9007199254740992', 'BG-1.1', '1', 1, [], null] as $index => $bad) {
    check("invalid number $index", report_number_id($bad) === null);
}
check('open', report_public_state('OPEN') === 'PENDING');
check('dismissed', report_public_state('DISMISSED') === 'NO_ACTION');
foreach (['WARNED', 'DELETED', 'HIDDEN'] as $decision) {
    check("private decision $decision", report_public_state($decision) === 'ACTION_TAKEN');
}
check('unknown fails closed', report_public_state('NEW') === null);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
