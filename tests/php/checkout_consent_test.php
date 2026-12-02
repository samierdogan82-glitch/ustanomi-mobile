<?php
declare(strict_types=1);

// Run: php tests/php/checkout_consent_test.php   (exit code 1 on failure)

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

$good = [
    'preInfoAccepted'          => true,
    'distanceContractAccepted' => true,
    'termsVersion'             => USTANOMI_TERMS_VERSION,
];

// Happy paths.
check('all accepted, current version', checkout_consent_errors($good) === []);
check('string flags accepted', checkout_consent_errors([
    'preInfoAccepted' => '1', 'distanceContractAccepted' => 'true', 'termsVersion' => USTANOMI_TERMS_VERSION,
]) === []);
check('int flags accepted', checkout_consent_errors([
    'preInfoAccepted' => 1, 'distanceContractAccepted' => 1, 'termsVersion' => ' ' . USTANOMI_TERMS_VERSION,
]) === []);

// Each field is reported on its own.
$e = checkout_consent_errors(['distanceContractAccepted' => true, 'termsVersion' => USTANOMI_TERMS_VERSION]);
check('missing preInfoAccepted', array_keys($e) === ['preInfoAccepted'] && $e['preInfoAccepted'] === USTANOMI_CONSENT_MSG_PRE_INFO);
$e = checkout_consent_errors(['preInfoAccepted' => true, 'distanceContractAccepted' => false, 'termsVersion' => USTANOMI_TERMS_VERSION]);
check('false distanceContractAccepted', array_keys($e) === ['distanceContractAccepted'] && $e['distanceContractAccepted'] === USTANOMI_CONSENT_MSG_CONTRACT);
$e = checkout_consent_errors(['preInfoAccepted' => true, 'distanceContractAccepted' => true, 'termsVersion' => '2020-01-01']);
check('stale termsVersion (old app → update message)', array_keys($e) === ['termsVersion'] && $e['termsVersion'] === USTANOMI_CONSENT_MSG_APP_OUTDATED);
$e = checkout_consent_errors(['preInfoAccepted' => true, 'distanceContractAccepted' => true]);
check('missing termsVersion', array_keys($e) === ['termsVersion']);
$e = checkout_consent_errors(['preInfoAccepted' => 'yes', 'distanceContractAccepted' => 'on', 'termsVersion' => USTANOMI_TERMS_VERSION]);
check('"yes"/"on" are not true', count($e) === 2);

// Missing or malformed consents object reports all three fields.
check('null payload reports all fields', count(checkout_consent_errors(null)) === 3);
check('empty array reports all fields', count(checkout_consent_errors([])) === 3);
check('string payload reports all fields', count(checkout_consent_errors('true')) === 3);

// Error envelope for the 400 answer.
$p = consent_error_payload(checkout_consent_errors([]));
check('envelope code', $p['errorCode'] === 'CONSENT_REQUIRED' && $p['status'] === 'error');
check('envelope first message is pre-info', $p['message'] === USTANOMI_CONSENT_MSG_PRE_INFO);
check('envelope has three field errors', count($p['errors']) === 3);

// Documents and their slugs match the app's legal texts.
check('two checkout docs', USTANOMI_CHECKOUT_CONSENT_DOCS === ['on-bilgilendirme', 'mesafeli-sozlesme']);
check('checkout docs differ from sign-in docs', array_intersect(USTANOMI_CHECKOUT_CONSENT_DOCS, USTANOMI_CONSENT_DOCS) === []);
$dart = (string)file_get_contents(__DIR__ . '/../../flutter_app/lib/features/legal/legal_texts.dart');
foreach (USTANOMI_CHECKOUT_CONSENT_DOCS as $slug) {
    check("app knows slug $slug", str_contains($dart, "slug: '$slug'"));
    check("legal/$slug.html published", is_file(__DIR__ . "/../../legal/$slug.html"));
}

// Rows written after a checkout: one per document, tied to the job.
$rows = checkout_consent_rows(7, '10.0.0.7', 42);
check('one row per document', count($rows) === 2);
check('row slugs', array_column($rows, 'doc_slug') === USTANOMI_CHECKOUT_CONSENT_DOCS);
check('rows carry user, version and job', $rows[0]['user_id'] === 7
    && $rows[0]['version'] === USTANOMI_TERMS_VERSION
    && $rows[0]['service_request_id'] === 42
    && $rows[1]['service_request_id'] === 42);
$long = checkout_consent_rows(1, str_repeat('f', 60), 1);
check('ip is cut to 45 chars', mb_strlen($long[0]['ip']) === 45);

// Migration and schema both add the context column.
$schema = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
check('schema has service_request_id on user_consents', preg_match('/CREATE TABLE IF NOT EXISTS user_consents.*?service_request_id INT UNSIGNED NULL/s', $schema) === 1);
check('migration exists', is_file(__DIR__ . '/../../database/migrations/2026_11_30_user_consents_context.sql'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
