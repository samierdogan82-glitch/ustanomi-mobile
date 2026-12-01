<?php

declare(strict_types=1);

// Run: php tests/php/crash_reports_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/crash-reports.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Scrubbing personal data ---
$s = crash_scrub('Failed for ali.veli@example.com phone +90 555 111 22 33 iban TR33 0006 1005 1978 6457 8413 26');
check('email removed', !str_contains($s, 'example.com') && str_contains($s, '<email>'));
check('phone removed', !str_contains($s, '555 111') && str_contains($s, '<number>'));
check('iban removed', !str_contains($s, '1978') && str_contains($s, '<iban>'));
check('tckn-like digits removed', !str_contains(crash_scrub('tckn 10000000146 bad'), '10000000146'));
check('url query removed', crash_scrub('GET https://ustanomi.com/api/me.php?token=abc&x=1 failed') === 'GET https://ustanomi.com/api/me.php?<q> failed');
check('bearer token removed', !str_contains(crash_scrub('Authorization: Bearer eyJhbGciOi.payload.sig'), 'eyJ'));
check('long secret removed', !str_contains(crash_scrub('key=' . str_repeat('a1B2', 10)), 'a1B2a1B2'));
check('ordinary text kept', crash_scrub('Null check operator used on a null value') === 'Null check operator used on a null value');

// --- Grouping ---
$a = crash_fingerprint('flutter', 'RangeError (index): Invalid value: Not in inclusive range 0..3: 7', "#0 List.[] (dart:core)\n#1 FeedScreen.build (package:x/feed.dart:120:5)");
$b = crash_fingerprint('flutter', 'RangeError (index): Invalid value: Not in inclusive range 0..9: 12', "#0 List.[] (dart:core)\n#1 FeedScreen.build (package:x/feed.dart:121:7)");
check('same error with different numbers groups together', $a === $b);
check('different kind is a different group', $a !== crash_fingerprint('async', 'RangeError (index): Invalid value: Not in inclusive range 0..3: 7', "#0 List.[] (dart:core)\n#1 FeedScreen.build (package:x/feed.dart:120:5)"));
check('different top frame is a different group', $a !== crash_fingerprint('flutter', 'RangeError (index): Invalid value: Not in inclusive range 0..3: 7', "#0 List.[] (dart:core)\n#1 ProfileScreen.build (package:x/p.dart:1:1)"));
check('quoted values normalized', crash_normalize("No route for '/jobs/12'") === crash_normalize("No route for '/jobs/99'"));
check('fingerprint is sha256 hex', (bool)preg_match('/^[0-9a-f]{64}$/', $a));

// --- Validation ---
$ok = crash_report_row(['kind' => 'flutter', 'message' => 'Boom for x@y.com', 'stack' => "#0 a\n#1 b", 'appVersion' => '1.4.0+12', 'platform' => 'Android', 'osVersion' => 'Android 14 (API 34)']);
check('valid report accepted', $ok['ok'] === true);
check('message scrubbed in row', $ok['row']['message'] === 'Boom for <email>');
check('platform lower-cased', $ok['row']['platform'] === 'android');
check('os version kept', $ok['row']['os_version'] === 'Android 14 (API 34)');
check('unknown kind rejected', crash_report_row(['kind' => 'x', 'message' => 'm', 'appVersion' => '1']) === ['ok' => false, 'error' => 'INVALID_KIND']);
check('empty message rejected', crash_report_row(['kind' => 'zone', 'message' => '  ', 'appVersion' => '1'])['error'] === 'MESSAGE_REQUIRED');
check('bad version rejected', crash_report_row(['kind' => 'zone', 'message' => 'm', 'appVersion' => '1.0; DROP TABLE'])['error'] === 'INVALID_VERSION');
check('missing version rejected', crash_report_row(['kind' => 'zone', 'message' => 'm'])['error'] === 'INVALID_VERSION');
check('unknown platform becomes other', crash_report_row(['kind' => 'zone', 'message' => 'm', 'appVersion' => '1', 'platform' => 'symbian'])['row']['platform'] === 'other');
$long = crash_report_row(['kind' => 'zone', 'message' => str_repeat('ç', 2000), 'stack' => str_repeat("#0 frame (x.dart)\n", 400), 'appVersion' => '1']);
check('message capped at 500 chars (multibyte safe)', mb_strlen($long['row']['message']) === 500 && mb_check_encoding($long['row']['message'], 'UTF-8'));
check('stack capped', mb_strlen($long['row']['stack']) === CRASH_STACK_MAX);
check('os version stripped of markup', crash_report_row(['kind' => 'zone', 'message' => 'm', 'appVersion' => '1', 'osVersion' => '<script>x</script>14'])['row']['os_version'] === 'scriptx/script14');

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
