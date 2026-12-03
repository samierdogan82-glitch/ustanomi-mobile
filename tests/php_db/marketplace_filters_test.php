<?php
declare(strict_types=1);

/**
 * search_marketplace.php over HTTP against the local server (T1_BASE_URL,
 * default http://127.0.0.1:8099):
 *  - onlyEfatura=1 keeps only pros with users.efatura_badge = 1 and every row
 *    reports `hasEfatura`;
 *  - `isKycVerified` is true only for a verified KYC status (a pending or
 *    rejected application is not "onaylı").
 * Fixture rows are tagged MKTTEST and removed afterwards. Skips cleanly
 * without a local MySQL.
 *
 * Run: php tests/php_db/marketplace_filters_test.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';

load_env_file();
if (!in_array(getenv('DB_HOST') ?: '', ['127.0.0.1', 'localhost', '::1'], true)) {
    echo "SKIPPED: no local DB_HOST configured (this is expected in CI).\n";
    exit(0);
}

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

function search(string $base, array $query): array
{
    $ch = curl_init($base . '/api/search_marketplace.php?' . http_build_query($query));
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 10]);
    $body = curl_exec($ch);
    curl_close($ch);
    $json = is_string($body) ? json_decode($body, true) : null;
    $rows = [];
    foreach (($json['results'] ?? []) as $r) {
        $rows[(string)$r['skillTitle']] = $r;
    }
    return $rows;
}

$pdo = db();
$base = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$cleanup = static function () use ($pdo): void {
    $ids = $pdo->query("SELECT id FROM users WHERE email LIKE 'mkttest-%@test.local'")->fetchAll(PDO::FETCH_COLUMN);
    if ($ids !== []) {
        $in = implode(',', array_map('intval', $ids));
        $pdo->exec("DELETE FROM talent_posts WHERE author_user_id IN ($in)");
        $pdo->exec("DELETE FROM user_kyc_identities WHERE user_id IN ($in)");
        $pdo->exec("DELETE FROM pro_social_profiles WHERE user_id IN ($in)");
        $pdo->exec("DELETE FROM users WHERE id IN ($in)");
    }
};
$cleanup();

try {
    $user = $pdo->prepare('INSERT INTO users (email, phone, password_hash, full_name, role, is_verified_master, efatura_badge) VALUES (:e, "", "x", :n, "MASTER", 1, :f)');
    $post = $pdo->prepare('INSERT INTO talent_posts (author_user_id, pro_handle, cluster_code, skill_title, description) VALUES (:u, :h, "DIGITAL_AI", :t, "")');
    $profile = $pdo->prepare('INSERT INTO pro_social_profiles (user_id, handle, profession_title, city) VALUES (:u, :h, "Yazılım & Web", "İstanbul")');
    $kyc = $pdo->prepare('INSERT INTO user_kyc_identities (user_id, tckn_sha256, tckn_masked, kvkk_consent_at, escrow_contract_consent_at, kyc_status) VALUES (:u, :t, "*******0000", NOW(), NOW(), :s)');

    $make = static function (string $tag, int $efatura, ?string $kycStatus) use ($pdo, $user, $post, $profile, $kyc): void {
        $user->execute([':e' => "mkttest-$tag@test.local", ':n' => "MKTTEST $tag", ':f' => $efatura]);
        $id = (int)$pdo->lastInsertId();
        $profile->execute([':u' => $id, ':h' => "mkttest_$tag"]);
        $post->execute([':u' => $id, ':h' => "mkttest_$tag", ':t' => "MKTTEST $tag"]);
        if ($kycStatus !== null) {
            $kyc->execute([':u' => $id, ':t' => hash('sha256', "mkttest-$tag"), ':s' => $kycStatus]);
        }
    };
    $make('efatura', 1, 'VERIFIED_ALGORITHMIC');
    $make('plain', 0, 'PENDING_REVIEW');

    $all = search($base, ['q' => 'MKTTEST']);
    check('both fixture posts are found', isset($all['MKTTEST efatura'], $all['MKTTEST plain']));
    check('rows report hasEfatura', ($all['MKTTEST efatura']['hasEfatura'] ?? null) === true
        && ($all['MKTTEST plain']['hasEfatura'] ?? null) === false);

    $only = search($base, ['q' => 'MKTTEST', 'onlyEfatura' => '1']);
    check('onlyEfatura=1 keeps only the e-invoice pro', array_keys($only) === ['MKTTEST efatura']);

    check('verified KYC -> isKycVerified', ($all['MKTTEST efatura']['isKycVerified'] ?? null) === true);
    check('pending KYC is not "onaylı"', ($all['MKTTEST plain']['isKycVerified'] ?? null) === false);
} finally {
    $cleanup();
}

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
