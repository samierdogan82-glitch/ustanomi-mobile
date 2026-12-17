<?php
declare(strict_types=1);

// Run: php tests/php/consent_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/consent.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$today = new DateTimeImmutable('2026-11-29');

// Version: exact match only, whitespace tolerated.
check('version is a date with an optional revision', preg_match('/^\d{4}-\d{2}-\d{2}(?:\.\d+)?$/', USTANOMI_TERMS_VERSION) === 1);
check('current version accepted', consent_version_is_current(USTANOMI_TERMS_VERSION));
check('padded version accepted', consent_version_is_current(' ' . USTANOMI_TERMS_VERSION . ' '));
check('older version rejected', !consent_version_is_current('2026-01-01'));
check('older legal revision requires new consent', !consent_version_is_current('2026-12-15.2'));
check('pre-W07 terms require new consent', !consent_version_is_current('2026-12-17'));
check('null version rejected', !consent_version_is_current(null));
check('empty version rejected', !consent_version_is_current(''));

// App and server must publish the same version string.
$dart = (string)file_get_contents(__DIR__ . '/../../flutter_app/lib/features/legal/legal_texts.dart');
check('kLegalVersion matches', str_contains($dart, "kLegalVersion = '" . USTANOMI_TERMS_VERSION . "'"));

// Birth date parsing.
check('iso date parsed', consent_parse_birth_date('2000-05-17', $today) === '2000-05-17');
check('turkish date parsed', consent_parse_birth_date('17.05.2000', $today) === '2000-05-17');
check('slash date parsed', consent_parse_birth_date('7/5/2000', $today) === '2000-05-07');
check('impossible date rejected', consent_parse_birth_date('2000-02-30', $today) === null);
check('future date rejected', consent_parse_birth_date('2027-01-01', $today) === null);
check('garbage rejected', consent_parse_birth_date('yesterday', $today) === null);
check('year before 1900 rejected', consent_parse_birth_date('1850-01-01', $today) === null);

// Age: completed years, birthday boundary inclusive.
check('18 today is adult', consent_is_adult('2008-11-29', $today));
check('18 tomorrow is not', !consent_is_adult('2008-11-30', $today));
check('17 is not adult', !consent_is_adult('2009-01-01', $today));
check('40 is adult', consent_is_adult('1986-03-03', $today));
check('age of future date is 0', consent_age_on('2030-01-01', $today) === 0);
check('bad format age is 0', consent_age_on('nope', $today) === 0);

// Payload validation.
$ok = validate_signup_consent(['ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION], $today);
check('minimal valid payload', $ok['errors'] === [] && $ok['values']['birthDate'] === null && $ok['underage'] === false);
$ok = validate_signup_consent(['ageConfirmed' => 'true', 'termsVersion' => USTANOMI_TERMS_VERSION, 'birthDate' => '01.01.1990'], $today);
check('string true accepted, birth date normalised', $ok['errors'] === [] && $ok['values']['birthDate'] === '1990-01-01');

$v = validate_signup_consent(['termsVersion' => USTANOMI_TERMS_VERSION], $today);
check('missing ageConfirmed is an error', isset($v['errors']['ageConfirmed']) && !isset($v['errors']['termsVersion']));
$v = validate_signup_consent(['ageConfirmed' => false, 'termsVersion' => USTANOMI_TERMS_VERSION], $today);
check('false ageConfirmed is an error', isset($v['errors']['ageConfirmed']));
$v = validate_signup_consent(['ageConfirmed' => true, 'termsVersion' => '2020-01-01'], $today);
check('stale termsVersion is an error', isset($v['errors']['termsVersion']) && !isset($v['errors']['ageConfirmed']));
check('stale termsVersion says: update the app', $v['errors']['termsVersion'] === USTANOMI_CONSENT_MSG_APP_OUTDATED);
$p = consent_error_payload($v['errors']);
check('payload carries current version + appUpdateRequired', $p['currentTermsVersion'] === USTANOMI_TERMS_VERSION && $p['appUpdateRequired'] === true && $p['errorCode'] === 'CONSENT_REQUIRED');
check('checkout consent: stale version also says update', checkout_consent_errors(['preInfoAccepted' => true, 'distanceContractAccepted' => true, 'termsVersion' => '2020-01-01'])['termsVersion'] === USTANOMI_CONSENT_MSG_APP_OUTDATED);
$v = validate_signup_consent(['ageConfirmed' => true], $today);
check('missing termsVersion is an error', isset($v['errors']['termsVersion']));
check('missing termsVersion is a consent error, not an app update', $v['errors']['termsVersion'] === USTANOMI_CONSENT_MSG_VERSION && consent_error_payload($v['errors'])['appUpdateRequired'] === false);
$v = validate_signup_consent([], $today);
check('empty payload reports both fields', count($v['errors']) === 2);

$v = validate_signup_consent(['ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION, 'birthDate' => '2010-06-06'], $today);
check('minor is rejected', isset($v['errors']['birthDate']) && $v['underage'] === true);
check('minor birth date is not kept', $v['values']['birthDate'] === null);
check('minor message', $v['errors']['birthDate'] === USTANOMI_CONSENT_MSG_UNDERAGE);
$v = validate_signup_consent(['ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION, 'birthDate' => '31.02.2000'], $today);
check('unparseable birth date is an error, not underage', isset($v['errors']['birthDate']) && $v['underage'] === false);

// needsConsent decision from a users row.
check('no version needs consent', user_needs_consent(['id' => 1]));
check('null version needs consent', user_needs_consent(['terms_version' => null]));
check('old version needs consent', user_needs_consent(['terms_version' => '2025-01-01']));
check('current version does not', !user_needs_consent(['terms_version' => USTANOMI_TERMS_VERSION]));

// Error envelope.
$p = consent_error_payload(['termsVersion' => USTANOMI_CONSENT_MSG_VERSION], ['verified' => false]);
check('envelope status error', $p['status'] === 'error' && $p['success'] === false);
check('envelope code', $p['errorCode'] === 'CONSENT_REQUIRED');
check('envelope message is first error', $p['message'] === USTANOMI_CONSENT_MSG_VERSION);
check('envelope keeps field errors', $p['errors']['termsVersion'] === USTANOMI_CONSENT_MSG_VERSION);
check('envelope merges extra', $p['verified'] === false);
check('envelope is JSON-safe', json_encode($p, JSON_UNESCAPED_UNICODE) !== false);

// Client IP falls back to a placeholder, never an empty string.
check('ip from REMOTE_ADDR', consent_client_ip(['REMOTE_ADDR' => '10.0.0.7']) === '10.0.0.7');
check('ip placeholder when unknown', consent_client_ip([]) === '0.0.0.0');

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
