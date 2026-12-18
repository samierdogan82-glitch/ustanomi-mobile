<?php
declare(strict_types=1);

// Run: php -d extension=pdo_sqlite tests/php/identity_hash_upgrade_test.php

require_once __DIR__ . '/../../includes/identity-hash.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$prev = getenv(IDENTITY_HASH_KEY_ENV);

// Key validation
putenv(IDENTITY_HASH_KEY_ENV);
$missing = '';
try {
    identity_hash_key();
} catch (RuntimeException $e) {
    $missing = $e->getMessage();
}
check('missing USTANOMI_ID_HASH_KEY throws naming env var', str_contains($missing, IDENTITY_HASH_KEY_ENV));

$bad = false;
try {
    identity_hash_key(base64_encode('short'));
} catch (RuntimeException) {
    $bad = true;
}
check('short identity hash key rejected', $bad);

$keyA = random_bytes(32);
$keyB = random_bytes(32);
while ($keyB === $keyA) {
    $keyB = random_bytes(32);
}
check('SD-2 chained HMAC over v1 sha256 matches direct identity_hash and rotates with key',
    identity_hash('626 018 159 64', $keyA) === identity_hash('62601815964', $keyA)
    && identity_hash('62601815964', $keyA) === identity_hash_upgrade(identity_hash_v1('62601815964'), $keyA)
    && identity_hash('62601815964', $keyA) !== identity_hash_v1('62601815964')
    && identity_hash('62601815964', $keyA) !== identity_hash('62601815964', $keyB));

$badV1 = false;
try {
    identity_hash_upgrade('not-a-hex-digest', $keyA);
} catch (InvalidArgumentException) {
    $badV1 = true;
}
check('identity_hash_upgrade rejects non-hex input', $badV1);

if (extension_loaded('pdo_sqlite')) {
    $db = new PDO('sqlite::memory:');
    $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $db->exec('CREATE TABLE user_kyc_identities (id INTEGER PRIMARY KEY, user_id INT, tckn_sha256 TEXT UNIQUE, tckn_hash_v INT)');
    $db->exec('CREATE TABLE pro_payout_profiles (user_id INTEGER PRIMARY KEY, tax_id_hash TEXT, tax_id_hash_v INT)');

    $t1 = '62601815964';
    $t2 = '18301661332';
    $t3 = '10000000146';

    $db->prepare('INSERT INTO user_kyc_identities VALUES (1, 10, ?, 1), (2, 11, ?, 1), (3, 12, ?, 2)')
        ->execute([identity_hash_v1($t1), identity_hash_v1($t2), identity_hash($t3, $keyA)]);
    $db->prepare('INSERT INTO pro_payout_profiles VALUES (10, ?, 1), (12, ?, 2)')
        ->execute([identity_hash_v1($t1), identity_hash($t3, $keyA)]);

    $dry = identity_upgrade_v1_rows($db, $keyA, false);
    check('dry-run counts v1 rows without mutating',
        $dry['ok'] && !$dry['apply'] && $dry['kyc_v1'] === 2 && $dry['payout_v1'] === 1
        && $dry['kyc_upgraded'] === 0 && $dry['payout_upgraded'] === 0 && $dry['remaining_v1'] === 3
        && (int)$db->query('SELECT tckn_hash_v FROM user_kyc_identities WHERE user_id = 10')->fetchColumn() === 1);

    $app = identity_upgrade_v1_rows($db, $keyA, true);
    check('SD-2 apply upgrades all v1 rows in-place with zero plaintext',
        $app['ok'] && $app['kyc_upgraded'] === 2 && $app['payout_upgraded'] === 1 && $app['remaining_v1'] === 0
        && (int)$db->query('SELECT tckn_hash_v FROM user_kyc_identities WHERE user_id = 10')->fetchColumn() === 2
        && $db->query('SELECT tckn_sha256 FROM user_kyc_identities WHERE user_id = 10')->fetchColumn() === identity_hash($t1, $keyA)
        && $db->query('SELECT tckn_sha256 FROM user_kyc_identities WHERE user_id = 11')->fetchColumn() === identity_hash($t2, $keyA)
        && (int)$db->query('SELECT tax_id_hash_v FROM pro_payout_profiles WHERE user_id = 10')->fetchColumn() === 2
        && $db->query('SELECT tax_id_hash FROM pro_payout_profiles WHERE user_id = 10')->fetchColumn() === identity_hash($t1, $keyA)
        && $db->query('SELECT tckn_sha256 FROM user_kyc_identities WHERE user_id = 12')->fetchColumn() === identity_hash($t3, $keyA));

    $again = identity_upgrade_v1_rows($db, $keyA, true);
    check('re-run is idempotent with 0 remaining v1 rows',
        $again['ok'] && $again['kyc_v1'] === 0 && $again['payout_v1'] === 0
        && $again['kyc_upgraded'] === 0 && $again['payout_upgraded'] === 0 && $again['remaining_v1'] === 0);

    // Collision detection: a v1 row whose upgraded HMAC collides with an existing v2 row aborts cleanly.
    $db->prepare('INSERT INTO user_kyc_identities VALUES (4, 13, ?, 1)')->execute([identity_hash_v1($t3)]);
    $col = identity_upgrade_v1_rows($db, $keyA, true);
    check('UNIQUE collision aborts without mutating and reports internal user IDs only',
        !$col['ok']
        && in_array(12, $col['collision_user_ids'], true)
        && in_array(13, $col['collision_user_ids'], true)
        && (int)$db->query('SELECT tckn_hash_v FROM user_kyc_identities WHERE user_id = 13')->fetchColumn() === 1);
} else {
    echo "SKIPPED: pdo_sqlite not loaded\n";
}

$prev === false ? putenv(IDENTITY_HASH_KEY_ENV) : putenv(IDENTITY_HASH_KEY_ENV . '=' . $prev);
echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
