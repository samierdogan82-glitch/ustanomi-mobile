<?php
declare(strict_types=1);

/**
 * K15 over real HTTP against the isolated local e2e database:
 *  - a paid job that never started can be disputed by its customer,
 *  - only the assigned pro can say "işi bitirdim" (mark_done), once,
 *  - scripts/escrow-auto-release.php releases a finished job after
 *    ESCROW_AUTO_RELEASE_DAYS, but never one with an open admin approval.
 *   E2E_BASE=http://127.0.0.1:8766 E2E_TMP=C:/Projeler/.tmp DB_NAME=ustanomi_e2e \
 *   E2E_PHONES=... E2E_OTP=... php -d extension=curl tests/e2e/job_completion_http.php
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/consent.php';
require_once __DIR__ . '/../../includes/escrow-jobs.php';
load_env_file(getenv('USTANOMI_ENV_FILE') ?: null);

if (getenv('DB_HOST') !== '127.0.0.1' || getenv('DB_PORT') !== '3307'
    || !str_starts_with((string)getenv('DB_NAME'), 'ustanomi_e2e')) {
    fwrite(STDERR, "refuse: only the isolated local e2e database\n");
    exit(2);
}
$base   = rtrim((string)getenv('E2E_BASE'), '/');
$phones = array_values(array_filter(array_map('trim', explode(',', (string)getenv('E2E_PHONES')))));
$otp    = (string)getenv('E2E_OTP');
if (!preg_match('#^http://127\.0\.0\.1:\d+$#', $base) || count($phones) < 3 || $otp === '') {
    fwrite(STDERR, "need E2E_BASE (local), 3 E2E_PHONES, E2E_OTP\n");
    exit(2);
}
$pdo = db();
$fail = 0;
function check(string $name, bool $ok, string $extra = ''): void
{
    global $fail;
    $ok ?: $fail++;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($ok || $extra === '' ? '' : "  -> $extra") . "\n";
}

final class AppClient
{
    private string $jar;
    private ?string $csrf = null;
    public int $id = 0;

    public function __construct(private string $base)
    {
        $this->jar = tempnam(getenv('E2E_TMP') ?: sys_get_temp_dir(), 'e2e') ?: throw new RuntimeException('tmp');
    }

    /** @return array{0:int,1:mixed} */
    public function req(string $method, string $path, ?array $json = null): array
    {
        $ch = curl_init($this->base . $path);
        $h = [];
        if ($this->csrf !== null) {
            $h[] = 'X-CSRF-Token: ' . $this->csrf;
        }
        if ($json !== null) {
            $h[] = 'Content-Type: application/json';
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json));
        }
        curl_setopt_array($ch, [CURLOPT_CUSTOMREQUEST => $method, CURLOPT_RETURNTRANSFER => true,
            CURLOPT_COOKIEJAR => $this->jar, CURLOPT_COOKIEFILE => $this->jar, CURLOPT_HTTPHEADER => $h, CURLOPT_TIMEOUT => 30]);
        $body = (string)curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        return [$code, json_decode($body, true)];
    }

    public function login(string $phone, string $otp): void
    {
        [, $j] = $this->req('GET', '/api/csrf.php');
        $this->csrf = (string)($j['csrf_token'] ?? '');
        [$c1] = $this->req('POST', '/api/send_otp.php', ['phone' => $phone, 'purpose' => 'login']);
        [$c2, $v] = $this->req('POST', '/api/verify_otp.php', [
            'phone' => $phone, 'otp' => $otp, 'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION,
        ]);
        if ($c1 !== 200 || $c2 !== 200 || empty($v['verified'])) {
            throw new RuntimeException("login failed ($c1/$c2)");
        }
        $this->csrf = (string)($v['csrfToken'] ?? $v['csrf_token'] ?? $this->csrf);
        [, $me] = $this->req('GET', '/api/me.php');
        $this->id = (int)($me['user']['id'] ?? $me['id'] ?? 0);
        if ($this->id <= 0) {
            throw new RuntimeException('no user id after login');
        }
    }

    public function jobs(array $json): array
    {
        return $this->req('POST', '/api/escrow_jobs.php', $json);
    }
}

$cust = new AppClient($base);
$cust->login($phones[0], $otp);
$pro = new AppClient($base);
$pro->login($phones[1], $otp);
$other = new AppClient($base);
$other->login($phones[2], $otp);
// Roles are read from the database on every request.
$pdo->prepare("UPDATE users SET role = 'CUSTOMER', is_suspended = 0 WHERE id = :id")->execute([':id' => $cust->id]);
$pdo->prepare("UPDATE users SET role = 'MASTER', is_verified_master = 1, is_suspended = 0 WHERE id IN (:a, :b)")
    ->execute([':a' => $pro->id, ':b' => $other->id]);

$run = bin2hex(random_bytes(3));
function job(PDO $pdo, int $cust, int $pro, string $status, string $run, string $tag): int
{
    $pdo->prepare('INSERT INTO service_requests (request_code, customer_id, master_id, category, city, district, title, description, agreed_amount_cents, escrow_status, created_at)
        VALUES (:c, :cu, :pr, "Elektrik", "Konya", "Merkez", :t, "E2E", 50000, :s, UTC_TIMESTAMP())')
        ->execute([':c' => "E2E-$tag-$run", ':cu' => $cust, ':pr' => $pro, ':t' => "E2E $tag $run", ':s' => $status]);
    $id = (int)$pdo->lastInsertId();
    $pdo->prepare('INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status) VALUES (:r, "FAKE", :ref, 50000, "HELD")')
        ->execute([':r' => $id, ':ref' => "FAKE-PAY-$tag-$run"]);
    return $id;
}
$col = fn (string $sql) => $pdo->query($sql)->fetchColumn();

// 1) Dispute before the work starts.
$j1 = job($pdo, $cust->id, $pro->id, 'FUNDS_HELD_IN_POOL', $run, 'nostart');
[$c, $j] = $pro->jobs(['action' => 'transition_escrow', 'request_id' => $j1, 'next_status' => 'DISPUTED',
    'reason_code' => 'NOT_STARTED', 'description' => 'E2E: usta gelmedi, test itirazı.']);
check('pro cannot dispute a job before start', $c === 409 || $c === 403, json_encode([$c, $j]));
[$c, $j] = $cust->jobs(['action' => 'transition_escrow', 'request_id' => $j1, 'next_status' => 'DISPUTED',
    'reason_code' => 'NOT_STARTED', 'description' => 'E2E: usta gelmedi, test itirazı.']);
check('customer disputes a never-started job', $c === 200 && $col("SELECT escrow_status FROM service_requests WHERE id = $j1") === 'DISPUTED', json_encode([$c, $j]));
check('dispute case opened, money still held', (int)$col("SELECT COUNT(*) FROM dispute_cases WHERE service_request_id = $j1") === 1
    && $col("SELECT status FROM escrow_transactions WHERE service_request_id = $j1") === 'HELD');

// 2) "İşi bitirdim".
$j2 = job($pdo, $cust->id, $pro->id, 'WORK_IN_PROGRESS', $run, 'done');
[$c] = $cust->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('customer cannot mark done', $c === 403 || $c === 404, (string)$c);
[$c] = $other->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('another pro gets 404', $c === 404, (string)$c);
[$c, $j] = $pro->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('assigned pro marks done', $c === 200 && $col("SELECT work_done_at IS NOT NULL FROM service_requests WHERE id = $j2") == 1, json_encode([$c, $j]));
$first = $col("SELECT work_done_at FROM service_requests WHERE id = $j2");
[$c] = $pro->jobs(['action' => 'mark_done', 'request_id' => $j2]);
check('marking twice keeps the first time, one notification', $c === 200 && $col("SELECT work_done_at FROM service_requests WHERE id = $j2") === $first
    && (int)$col("SELECT COUNT(*) FROM user_notifications WHERE user_id = {$cust->id} AND title = 'Uzman işi bitirdiğini bildirdi' AND body LIKE '%E2E done $run%'") === 1);
[$c] = $pro->jobs(['action' => 'mark_done', 'request_id' => $j1]);
check('cannot mark a disputed job done', $c === 409, (string)$c);
[$c, $list] = $cust->req('GET', '/api/escrow_jobs.php');
$row = null;
foreach ((array)($list['requests'] ?? []) as $r) {
    if ((int)($r['id'] ?? 0) === $j2) {
        $row = $r;
    }
}
check('GET shows work_done_at and auto_release_days', is_array($row) && !empty($row['work_done_at']) && (int)($row['auto_release_days'] ?? 0) === ESCROW_AUTO_RELEASE_DAYS, json_encode($row));

// 3) Auto-release.
$j3 = job($pdo, $cust->id, $pro->id, 'WORK_IN_PROGRESS', $run, 'held');
$pdo->prepare('UPDATE service_requests SET work_done_at = UTC_TIMESTAMP() - INTERVAL :d DAY WHERE id IN (:a, :b)')
    ->execute([':d' => ESCROW_AUTO_RELEASE_DAYS + 1, ':a' => $j2, ':b' => $j3]);
$adm = (int)$col('SELECT id FROM admin_users ORDER BY id LIMIT 1');
$pdo->prepare("INSERT INTO admin_dual_approvals (action_type, service_request_id, amount_kurus, pro_net_kurus, platform_fee_kurus, customer_refund_kurus, requested_by_admin_id, reason, idempotency_key, status)
    VALUES ('ESCROW_REFUND', :r, 50000, 0, 0, 50000, :a, 'E2E: bekleyen iade.', :k, 'PENDING')")
    ->execute([':r' => $j3, ':a' => $adm, ':k' => "e2e-held-$run"]);
$php = PHP_BINARY;
$cmd = escapeshellarg($php) . ' -d extension_dir=' . escapeshellarg(dirname($php) . '/ext') . ' ' . escapeshellarg(__DIR__ . '/../../scripts/escrow-auto-release.php');
$out = (string)shell_exec($cmd . ' 2>&1');
check('cron ran', str_contains($out, 'released'), $out);
check('finished, unanswered job released', $col("SELECT escrow_status FROM service_requests WHERE id = $j2") === 'CUSTOMER_APPROVED_RELEASED'
    && $col("SELECT status FROM escrow_transactions WHERE service_request_id = $j2") === 'RELEASED_TO_MASTER');
check('job with a pending admin refund is left alone', $col("SELECT escrow_status FROM service_requests WHERE id = $j3") === 'WORK_IN_PROGRESS'
    && $col("SELECT status FROM escrow_transactions WHERE service_request_id = $j3") === 'HELD');
check('disputed job is never auto-released', $col("SELECT escrow_status FROM service_requests WHERE id = $j1") === 'DISPUTED');
$pdo->prepare("UPDATE admin_dual_approvals SET status = 'REJECTED' WHERE idempotency_key = :k")->execute([':k' => "e2e-held-$run"]);

echo "\n" . ($fail === 0 ? 'All tests passed.' : "$fail test(s) failed.") . "\n";
exit($fail === 0 ? 0 : 1);
