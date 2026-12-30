<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
require_once __DIR__ . '/../../includes/consent.php';
require_once __DIR__ . '/../../includes/escrow-jobs.php';
load_env_file(getenv('USTANOMI_ENV_FILE') ?: null);

if (getenv('DB_HOST') !== '127.0.0.1' || (getenv('DB_PORT') !== '3307' && !(getenv('USTANOMI_ENV') === 'test'
        && preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))
        && (int)getenv('DB_PORT') > 1024 && (int)getenv('DB_PORT') <= 65535))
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
    private CurlShareHandle $cookies;
    private ?string $csrf = null;
    public int $id = 0;

    public function __construct(private string $base)
    {
        $this->cookies = curl_share_init();
        curl_share_setopt($this->cookies, CURLSHOPT_SHARE, CURL_LOCK_DATA_COOKIE);
    }

    /** @return array{0:int,1:mixed} */
    public function req(string $method, string $path, ?array $json = null): array
    {
        $ch = $this->handle($method, $path, $json);
        $body = (string)curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        return [$code, json_decode($body, true)];
    }

    public function handle(string $method, string $path, ?array $json = null): CurlHandle
    {
        $ch = curl_init($this->base . $path);
        $h = [];
        if ($this->csrf !== null) {
            $h[] = 'X-CSRF-Token: ' . $this->csrf;
        }
        if (($json['video'] ?? $json['media'] ?? $json['document'] ?? null) instanceof CURLStringFile) {
            curl_setopt($ch, CURLOPT_POSTFIELDS, $json);
        } elseif ($json !== null) {
            $h[] = 'Content-Type: application/json';
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json));
        }
        curl_setopt_array($ch, [CURLOPT_CUSTOMREQUEST => $method, CURLOPT_RETURNTRANSFER => true,
            CURLOPT_SHARE => $this->cookies, CURLOPT_COOKIEFILE => '', CURLOPT_HTTPHEADER => $h, CURLOPT_TIMEOUT => 30]);
        return $ch;
    }

    public function fetchCsrf(): void
    {
        [, $j] = $this->req('GET', '/api/csrf.php');
        $this->csrf = (string)($j['csrf_token'] ?? '');
    }

    public function login(string $phone, string $otp): void
    {
        $this->fetchCsrf();
        [$c1] = $this->req('POST', '/api/send_otp.php', ['phone' => $phone, 'purpose' => 'login']);
        [$c2, $v] = $this->req('POST', '/api/verify_otp.php', [
            'phone' => $phone, 'otp' => $otp, 'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION,
        ]);
        if ($c1 !== 200 || $c2 !== 200 || empty($v['verified'])) {
            throw new RuntimeException("login failed ($c1/$c2)");
        }
        // Authentication rotates the session. Fetch the current token before writing.
        [, $fresh] = $this->req('GET', '/api/csrf.php');
        $this->csrf = (string)($fresh['csrf_token'] ?? '');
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
