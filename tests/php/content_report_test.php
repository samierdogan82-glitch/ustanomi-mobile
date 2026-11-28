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
check('rejects DM for now', rejects(['targetType' => 'DM_MESSAGE', 'targetId' => 1]) !== null);
check('rejects zero id', rejects(['targetType' => 'TALENT_POST', 'targetId' => 0]) !== null);
check('rejects non-numeric id', rejects(['targetType' => 'TALENT_POST', 'targetId' => '1 OR 1=1']) !== null);
check('rejects unknown reason', rejects(['targetType' => 'TALENT_POST', 'targetId' => 1, 'reasonCode' => 'DROP']) !== null);
check('OTHER needs details', rejects(['targetType' => 'TALENT_POST', 'targetId' => 1, 'reasonCode' => 'OTHER']) !== null);
check('OTHER with details passes', rejects(['targetType' => 'TALENT_POST', 'targetId' => 1, 'reasonCode' => 'OTHER', 'details' => 'Sahte usta']) === null);

$long = parse_content_report(['targetType' => 'PROFILE', 'targetId' => 7, 'reasonCode' => 'FRAUD', 'details' => str_repeat('a', 900)]);
check('details capped at 500', mb_strlen($long['details']) === 500);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
