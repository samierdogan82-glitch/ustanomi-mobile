<?php
declare(strict_types=1);

// Run: php tests/php/sms_sender_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/sms/sender_factory.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- FakeSender ---
FakeSender::reset();
$fake = new FakeSender();
$result = $fake->send('+905551234567', 'Kodunuz: 123456');
check('fake sender reports ok', $result->ok === true);
check('fake sender records the send', FakeSender::sent() === [
    ['phone' => '+905551234567', 'message' => 'Kodunuz: 123456'],
]);
FakeSender::reset();
check('reset clears the log', FakeSender::sent() === []);

// --- Factory: defaults to fake so nothing sends a real SMS by accident ---
check('unset provider defaults to fake', sms_sender_from_env('') instanceof FakeSender);
check('unknown provider falls back to fake', sms_sender_from_env('bogus') instanceof FakeSender);
check('explicit fake selects fake', sms_sender_from_env('fake') instanceof FakeSender);

// --- Netgsm ---
putenv('NETGSM_USERCODE');
putenv('NETGSM_PASSWORD');
putenv('NETGSM_SENDER_ID');
try {
    NetgsmSender::fromEnv();
    check('netgsm without env throws', false);
} catch (RuntimeException $e) {
    check('netgsm without env throws', true);
}
putenv('NETGSM_USERCODE=demo');
putenv('NETGSM_PASSWORD=demo');
putenv('NETGSM_SENDER_ID=USTANOMI');
$netgsm = NetgsmSender::fromEnv();
check('netgsm selected via factory once env is set', sms_sender_from_env('netgsm') instanceof NetgsmSender);
$netgsmReq = $netgsm->buildRequest('+905551234567', 'Kodunuz: 123456');
check('netgsm request strips the leading + from gsmno', $netgsmReq['gsmno'] === '905551234567');
check('netgsm request carries the sender header', $netgsmReq['msgheader'] === 'USTANOMI');
check('netgsm request never drops the message', $netgsmReq['message'] === 'Kodunuz: 123456');
putenv('NETGSM_USERCODE');
putenv('NETGSM_PASSWORD');
putenv('NETGSM_SENDER_ID');

// --- İleti Merkezi ---
putenv('ILETIMERKEZI_API_KEY');
putenv('ILETIMERKEZI_API_HASH');
putenv('ILETIMERKEZI_SENDER_ID');
try {
    IletiMerkeziSender::fromEnv();
    check('iletimerkezi without env throws', false);
} catch (RuntimeException $e) {
    check('iletimerkezi without env throws', true);
}
putenv('ILETIMERKEZI_API_KEY=demo');
putenv('ILETIMERKEZI_API_HASH=demo');
putenv('ILETIMERKEZI_SENDER_ID=USTANOMI');
$im = IletiMerkeziSender::fromEnv();
check('iletimerkezi selected via factory once env is set', sms_sender_from_env('iletimerkezi') instanceof IletiMerkeziSender);
$imBody = $im->buildRequest('+905551234567', 'Kodunuz: 123456');
check('iletimerkezi request never sets iys for OTP', $imBody['request']['order']['iys'] === '0');
check('iletimerkezi request carries the number without +', $imBody['request']['order']['message']['receipients']['number'] === ['905551234567']);
check('iletimerkezi request never drops the message', $imBody['request']['order']['message']['text'] === 'Kodunuz: 123456');
putenv('ILETIMERKEZI_API_KEY');
putenv('ILETIMERKEZI_API_HASH');
putenv('ILETIMERKEZI_SENDER_ID');

// --- Store-review bypass (USTANOMI_REVIEW_PHONES/OTP) must skip the real
// sender entirely: a reviewer's phone never reaches a paid SMS provider,
// and "prod" (no review env set, review_otp_for() null) is the only path
// that ever calls it. Static source check, no network/session needed. ---
$send = (string)file_get_contents(__DIR__ . '/../../api/send_otp.php');
check('send_otp.php exists', $send !== '');
$branches = explode('} else {', $send, 2);
check('send_otp has a reviewCode if/else split', count($branches) === 2);
if (count($branches) === 2) {
    [$nonReviewBranch, $afterElse] = $branches;
    $reviewBranchEnd = strpos($afterElse, "\n}\n");
    $reviewBranch = $reviewBranchEnd !== false ? substr($afterElse, 0, $reviewBranchEnd) : $afterElse;
    check('non-review branch calls the real sender', str_contains($nonReviewBranch, 'sms_sender_from_env()')
        && str_contains($nonReviewBranch, '->send('));
    check('review branch never calls the real sender', !str_contains($reviewBranch, 'sms_sender_from_env'));
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
