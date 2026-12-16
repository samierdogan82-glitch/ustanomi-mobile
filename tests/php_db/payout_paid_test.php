<?php
declare(strict_types=1);
/**
 * Fake gateway: deny real exports. Reconcile synthetic, pre-approved batches only.
 * (api/admin/finance.php payout_bank_file / payout_mark_paid).
 *
 * Needs a local MySQL test database and the API served at T1_BASE_URL;
 * skips cleanly (exit 0) if DB_HOST is not local, so CI never breaks.
 *
 * Run: php tests/php_db/payout_paid_test.php
 * Env: DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS, ADMIN_TOTP_KEY,
 * USTANOMI_PAYOUT_KEY, T1_BASE_URL (default http://127.0.0.1:8099).
 */
require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/payout.php';
load_env_file();
$host = getenv('DB_HOST') ?: '';
if (!in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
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

$baseUrl = getenv('T1_BASE_URL') ?: 'http://127.0.0.1:8099';
$pdo = db();

function http(string $jar, string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar,
        CURLOPT_CUSTOMREQUEST => $method, CURLOPT_HTTPHEADER => array_merge(['Content-Type: application/json'], $headers),
        CURLOPT_TIMEOUT => 10,
    ]);
    if ($body !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
    }
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    $json = json_decode($raw, true);
    return ['code' => $code, 'raw' => $raw, 'body' => is_array($json) ? $json : []];
}

function login(string $jar, string $baseUrl, string $email, string $password, string $secret): array
{
    http($jar, 'POST', "$baseUrl/api/admin/auth.php", ['action' => 'login', 'email' => $email, 'password' => $password]);
    http($jar, 'POST', "$baseUrl/api/admin/auth.php", ['action' => 'totp', 'code' => admin_totp_code($secret, time())]);
    $me = http($jar, 'GET', "$baseUrl/api/admin/auth.php?action=me");
    return ['csrf' => (string)($me['body']['csrf'] ?? ''), 'id' => (int)($me['body']['admin']['id'] ?? 0)];
}

// --- Fixture -------------------------------------------------------------
$pdo->exec("DELETE s FROM payout_settlements s JOIN escrow_transactions t ON t.id=s.tx_id WHERE t.provider_reference LIKE 'PP-TEST-%'");
$pdo->exec("DELETE FROM escrow_transactions WHERE provider_reference LIKE 'PP-TEST-%'");
$pdo->exec("DELETE FROM payout_batches WHERE batch_code LIKE 'PP-TEST-%'");
$pdo->exec("DELETE FROM service_requests WHERE request_code LIKE 'PP-TEST-%'");
$pdo->exec("DELETE FROM users WHERE email LIKE 'pp-test-%@test.local'");
$pdo->exec("DELETE FROM admin_users WHERE email LIKE 'pp-test-%@test.local'");

$mkAdmin = static function (string $email) use ($pdo): array {
    $secret = random_bytes(20);
    $password = bin2hex(random_bytes(16));
    $pdo->prepare("INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, is_active) VALUES (:e, :h, 'PP Test', 'FINANCE', :s, 1, 1)")
        ->execute([':e' => $email, ':h' => password_hash($password, PASSWORD_DEFAULT), ':s' => admin_encrypt_totp_secret($secret)]);
    $id = (int)$pdo->lastInsertId();
    // Past the 24 h money cooling-off for new admins (tested in dispute_four_eyes_test.php).
    $pdo->prepare('UPDATE admin_users SET created_at = NOW() - INTERVAL 2 DAY, role_changed_at = NULL WHERE id = :id')->execute([':id' => $id]);
    return ['id' => $id, 'email' => $email, 'password' => $password, 'secret' => $secret];
};
$adminA = $mkAdmin('pp-test-a@test.local');
$adminB = $mkAdmin('pp-test-b@test.local');

$mkUser = static function (string $email, string $role) use ($pdo): int {
    $pdo->prepare("INSERT INTO users (email, phone, password_hash, full_name, role) VALUES (:e, '5550000000', 'x', :n, :r)")
        ->execute([':e' => $email, ':n' => $email, ':r' => $role]);
    return (int)$pdo->lastInsertId();
};
$customer = $mkUser('pp-test-c@test.local', 'CUSTOMER');
$pro1 = $mkUser('pp-test-p1@test.local', 'MASTER');
$pro2 = $mkUser('pp-test-p2@test.local', 'MASTER');
$iban1 = 'TR330006100519786457841326';
$pdo->prepare("INSERT INTO pro_payout_profiles (user_id, legal_name, tax_id_hash, iban_encrypted, iban_masked, iban_last4, status) VALUES (:u, 'Usta Bir Ltd', :t, :i, 'TR33 **** 1326', '1326', 'READY')")
    ->execute([':u' => $pro1, ':t' => str_repeat('a', 64), ':i' => encrypt_iban($iban1)]);

$txs = [];
foreach ([[$pro1, 100000], [$pro1, 20000], [$pro2, 50000]] as $i => [$pro, $amount]) {
    $code = 'PP-TEST-' . $i;
    $pdo->prepare("INSERT INTO service_requests (request_code, customer_id, master_id, category, city, district, title, description, agreed_amount_cents, escrow_status) VALUES (:c, :cu, :m, 'boya', 'Istanbul', '-', 't', 'd', :a, 'CUSTOMER_APPROVED_RELEASED')")
        ->execute([':c' => $code, ':cu' => $customer, ':m' => $pro, ':a' => $amount]);
    $pdo->prepare("INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status) VALUES (:r, 'FAKE', :ref, :a, 'RELEASED_TO_MASTER')")
        ->execute([':r' => (int)$pdo->lastInsertId(), ':ref' => 'PP-TEST-' . $i, ':a' => $amount]);
    $txId = (int)$pdo->lastInsertId();
    $net = intdiv($amount * 88, 100);
    $fee = $amount - $net;
    $vat = intdiv($amount + 3, 6);
    $txs[] = ['tx_id'=>$txId, 'master_id'=>$pro, 'gross_kurus'=>$amount, 'pro_net_kurus'=>$net,
        'platform_fee_kurus'=>$fee, 'withheld_kurus'=>0, 'provider_fee_kurus'=>0, 'bank_net_kurus'=>$net];
    $pdo->prepare("INSERT INTO payout_settlements
        (tx_id,master_id,tax_status,tax_evidence,accountant_ref,exemption_reason,service_invoice,commission_invoice,
         provider_statement,refund_kurus,gross_kurus,vat_kurus,base_kurus,platform_fee_kurus,provider_fee_kurus,
         rate_bps,withheld_kurus,bank_net_kurus,rule_version,recorded_by,idempotency_key)
        VALUES (?,?,'EXEMPT','PP-TEST','PP-CPA','Synthetic test exception','PP-S','PP-C','PP-P',0,?,?,?,?,0,0,0,?,'PP-TEST',?,?)")
        ->execute([$txId,$pro,$amount,$vat,$amount-$vat,$fee,$net,$adminA['id'],'PP-TEST-' . $txId]);
}
$mkBatch = static function (string $code, array $items) use ($pdo, $adminA, $adminB): int {
    $g = array_sum(array_column($items, 'gross_kurus'));
    $n = array_sum(array_column($items, 'pro_net_kurus'));
    $pdo->prepare("INSERT INTO payout_batches (batch_code, idempotency_key, status, items_count, gross_kurus, pro_net_kurus, bank_net_kurus, platform_fee_kurus, items_json, created_by_admin_id, approved_by_admin_id, approved_at) VALUES (:c, :k, 'APPROVED', :cnt, :g, :n, :bank, :f, :j, :a, :b, NOW())")
        ->execute([':c' => $code, ':k' => strtolower($code) . '-idem-key', ':cnt' => count($items), ':g' => $g, ':n' => $n, ':bank' => $n, ':f' => $g - $n, ':j' => json_encode($items), ':a' => $adminA['id'], ':b' => $adminB['id']]);
    $id = (int)$pdo->lastInsertId();
    $mark = $pdo->prepare('UPDATE escrow_transactions SET payout_batch_id = :b WHERE id = :id');
    foreach ($items as $it) {
        $mark->execute([':b' => $id, ':id' => $it['tx_id']]);
    }
    return $id;
};
$okBatch = $mkBatch('PP-TEST-OK', [$txs[0], $txs[1]]);   // pro1 only: has a profile
$missBatch = $mkBatch('PP-TEST-MISS', [$txs[2]]);          // pro2: no profile

$jar = sys_get_temp_dir() . '/pp-test-cookies.jar';
@unlink($jar);
$b = login($jar, $baseUrl, $adminB['email'], $adminB['password'], $adminB['secret']);
check('admin logs in', $b['csrf'] !== '');

// --- Bank file -----------------------------------------------------------
foreach ([$okBatch, $missBatch] as $batch) {
    $file = http($jar, 'GET', "$baseUrl/api/admin/finance.php?action=payout_bank_file&batch_id=$batch");
    check("fake export refused for batch $batch", $file['code'] === 409
        && ($file['body']['error'] ?? '') === 'BANK_PAYOUT_NOT_ELIGIBLE');
    check('no IBAN or profile details exposed', !str_contains($file['raw'], $iban1) && !isset($file['body']['master_ids']));
    check('no successful export audited', (int)$pdo->query("SELECT COUNT(*) FROM admin_audit_log
        WHERE action='PAYOUT_BANK_FILE_EXPORTED' AND target_id='$batch'")->fetchColumn() === 0);
}

// A single bank transfer groups both transactions belonging to the same pro.
$hdr = static fn(string $s): array => ['X-Admin-Csrf: ' . $b['csrf'], 'Idempotency-Key: pp_test_' . $s . '_' . bin2hex(random_bytes(6))];
$bad = http($jar, 'POST', "$baseUrl/api/admin/finance.php", ['action' => 'payout_mark_paid', 'batch_id' => $okBatch, 'bank_reference' => 'x', 'reason' => 'Banka dekontu ile odendi'], $hdr('bad'));
check('bank reference required', $bad['code'] === 422 && ($bad['body']['error'] ?? '') === 'BANK_REFERENCE_REQUIRED');
$result = ['action'=>'payout_mark_paid', 'batch_id'=>$okBatch, 'bank_reference'=>'EFT-2026-0001',
    'reason'=>'Sentetik banka sonucunun kontrolü', 'bank_paid_kurus'=>105600];
$partial = http($jar, 'POST', "$baseUrl/api/admin/finance.php",
    ['failed_tx_ids'=>[$txs[1]['tx_id']], 'bank_paid_kurus'=>88000] + $result, $hdr('partial'));
check('one transfer cannot be split', $partial['code'] === 422 && ($partial['body']['error'] ?? '') === 'PARTIAL_BANK_TRANSFER_RESULT');
$wrong = http($jar, 'POST', "$baseUrl/api/admin/finance.php", ['bank_paid_kurus'=>105599] + $result, $hdr('wrong'));
check('one kurus mismatch refused', $wrong['code'] === 422 && ($wrong['body']['error'] ?? '') === 'BANK_AMOUNT_MISMATCH');
check('rejections leave batch approved', $pdo->query("SELECT status FROM payout_batches WHERE id=$okBatch")->fetchColumn() === 'APPROVED');
$paid = http($jar, 'POST', "$baseUrl/api/admin/finance.php", $result, $hdr('paid'));
check('both items paid together', ($paid['body']['status'] ?? '') === 'PAID' && ($paid['body']['items'] ?? 0) === 2);
$row = $pdo->query("SELECT * FROM payout_batches WHERE id=$okBatch")->fetch();
check('batch totals match settlement', $row['status'] === 'PAID' && (int)$row['items_count'] === 2
    && (int)$row['gross_kurus'] === 120000 && (int)$row['pro_net_kurus'] === 105600 && (int)$row['bank_net_kurus'] === 105600);
check('bank reference and payer stored', $row['bank_reference'] === 'EFT-2026-0001' && (int)$row['paid_by_admin_id'] === $adminB['id']);
check('both paid items stay in batch', (int)$pdo->query("SELECT COUNT(*) FROM escrow_transactions WHERE payout_batch_id=$okBatch")->fetchColumn() === 2);
check('one notification for the summed transfer', (int)$pdo->query("SELECT COUNT(*) FROM user_notifications
    WHERE user_id=$pro1 AND title='Hakedişin bankaya gönderildi' AND REPLACE(body, '.', '') LIKE '1056,00%'")->fetchColumn() === 1);
$again = http($jar, 'POST', "$baseUrl/api/admin/finance.php", ['action' => 'payout_mark_paid', 'batch_id' => $okBatch, 'bank_reference' => 'EFT-2026-0002', 'reason' => 'Ikinci kez isaretleme denemesi'], $hdr('again'));
check('cannot mark twice', $again['code'] === 409);
$file2 = http($jar, 'GET', "$baseUrl/api/admin/finance.php?action=payout_bank_file&batch_id=$okBatch");
check('no bank file after paid', $file2['code'] === 409);

// --- Every item returned -> CANCELLED -----------------------------------
$cancel = http($jar, 'POST', "$baseUrl/api/admin/finance.php", ['action' => 'payout_mark_paid', 'batch_id' => $missBatch, 'bank_reference' => 'EFT-2026-0003', 'bank_paid_kurus' => 0, 'failed_tx_ids' => [$txs[2]['tx_id']], 'reason' => 'Tum kalemler banka tarafindan iade edildi'], $hdr('cancel'));
check('all returned -> CANCELLED', ($cancel['body']['status'] ?? '') === 'CANCELLED');
check('cancelled item payable again', $pdo->query('SELECT payout_batch_id FROM escrow_transactions WHERE id = ' . $txs[2]['tx_id'])->fetchColumn() === null);
check('no notification for a cancelled batch', (int)$pdo->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $pro2")->fetchColumn() === 0);
$foreign = http($jar, 'POST', "$baseUrl/api/admin/finance.php", ['action' => 'payout_mark_paid', 'batch_id' => $missBatch, 'bank_reference' => 'EFT-2026-0004', 'reason' => 'Kapanmis paketi tekrar isaretleme'], $hdr('foreign'));
check('cancelled batch cannot be paid', $foreign['code'] === 409);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
