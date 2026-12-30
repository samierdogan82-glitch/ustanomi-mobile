<?php
declare(strict_types=1);

/**
 * Isolated MySQL 8.0 + PHP 8.2 HTTP E2E for T10 (098-105 account deletion,
 * logout/refresh token isolation, auth/role/CSRF/honeypot guards, 409 escrow
 * and unpaid-payout blockers, idempotent replay, and absence of fake HS-* IDs).
 */

if (getenv('USTANOMI_ENV') !== 'test' || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    exit(2);
}

require_once __DIR__ . '/job_clients.php';

function assertT10(string $name, bool $ok, string $detail = ''): void
{
    check('T10_HTTP ' . $name, $ok, $detail);
    if (!$ok) {
        exit(1);
    }
}

$rawReq = static function (string $method, string $path, ?array $json = null, ?string $csrf = null, ?string $cookie = null) use ($base): array {
    $ch = curl_init($base . $path);
    $h = [];
    if ($csrf !== null) {
        $h[] = 'X-CSRF-Token: ' . $csrf;
    }
    if ($json !== null) {
        $h[] = 'Content-Type: application/json';
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json, JSON_THROW_ON_ERROR));
    }
    if ($cookie !== null) {
        curl_setopt($ch, CURLOPT_COOKIE, $cookie);
    }
    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST  => $method,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_HTTPHEADER     => $h,
        CURLOPT_TIMEOUT        => 20,
    ]);
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$code, $raw, json_decode($raw, true)];
};

$otpDeviceLogin = static function (string $phone, string $ua) use ($base, $otp): array {
    $cookies = curl_share_init();
    curl_share_setopt($cookies, CURLSHOPT_SHARE, CURL_LOCK_DATA_COOKIE);
    $do = static function (string $method, string $path, ?array $json = null, ?string $csrf = null) use ($base, $cookies, $ua): array {
        $ch = curl_init($base . $path);
        $h = ['User-Agent: ' . $ua];
        if ($csrf !== null) {
            $h[] = 'X-CSRF-Token: ' . $csrf;
        }
        if ($json !== null) {
            $h[] = 'Content-Type: application/json';
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json, JSON_THROW_ON_ERROR));
        }
        curl_setopt_array($ch, [
            CURLOPT_CUSTOMREQUEST  => $method,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_SHARE          => $cookies,
            CURLOPT_COOKIEFILE     => '',
            CURLOPT_HTTPHEADER     => $h,
            CURLOPT_TIMEOUT        => 20,
        ]);
        $raw = (string)curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        return [$code, $raw, json_decode($raw, true)];
    };
    [, , $c0] = $do('GET', '/api/csrf.php');
    $csrf0 = (string)($c0['csrf_token'] ?? '');
    [$sCode] = $do('POST', '/api/send_otp.php', ['phone' => $phone, 'purpose' => 'login'], $csrf0);
    [$vCode, , $vBody] = $do('POST', '/api/verify_otp.php', [
        'phone' => $phone,
        'otp' => $otp,
        'ageConfirmed' => true,
        'termsVersion' => USTANOMI_TERMS_VERSION,
    ], $csrf0);
    if ($sCode !== 200 || $vCode !== 200 || empty($vBody['verified'])) {
        throw new RuntimeException("device login failed ($sCode/$vCode)");
    }
    [, , $c1] = $do('GET', '/api/csrf.php');
    $csrf1 = (string)($c1['csrf_token'] ?? '');
    [, , $me] = $do('GET', '/api/me.php');
    return [$do, $csrf1, (string)($vBody['refreshToken'] ?? ''), (int)($me['user']['id'] ?? $me['id'] ?? 0)];
};

// 1. Method / Auth / CSRF guards on api/delete_account.php
[$getCode] = $rawReq('GET', '/api/delete_account.php');
assertT10('GET /api/delete_account.php rejected with 405', $getCode === 405, "got=$getCode");

[$guestCode] = $rawReq('POST', '/api/delete_account.php', []);
assertT10('Guest POST without CSRF fails before auth/deletion', in_array($guestCode, [401, 403], true), "got=$guestCode");

// Create unauthenticated session with valid CSRF -> 401 UNAUTHENTICATED
$guestClient = new AppClient($base);
$guestClient->fetchCsrf();
[$guestAuthedCsrfCode] = $guestClient->req('POST', '/api/delete_account.php', []);
assertT10('Guest POST with valid CSRF rejected with 401', $guestAuthedCsrfCode === 401, "got=$guestAuthedCsrfCode");

// Re-use $cust (id), $pro (MASTER), $other (turned ADMIN for 403 check) from job_clients.php (3 OTPs).
// Perform 2 device OTP logins on $phones[0] (calls 4 & 5 of 5/300s WAF allowance):
$custPhone = $phones[0];
[$devA, $csrfA, $refreshA, $custId] = $otpDeviceLogin($custPhone, 'UstanomiDeviceA/1.0');
[$devB, $csrfB, $refreshB, $custIdB] = $otpDeviceLogin($custPhone, 'UstanomiDeviceB/1.0');
assertT10('both devices signed into same customer id with distinct refresh tokens',
    $custId > 0 && $custId === $custIdB && $refreshA !== '' && $refreshB !== '' && $refreshA !== $refreshB);

// Missing CSRF on delete_account rejected 403
[$noCsrfDelCode] = $devA('POST', '/api/delete_account.php', [], '');
assertT10('POST delete_account without CSRF rejected 403', $noCsrfDelCode === 403, "got=$noCsrfDelCode");

// Honeypot triggers 403 and leaves user active
[$hpCode, , $hpBody] = $devA('POST', '/api/delete_account.php', ['_hp_website' => 'https://bot.invalid'], $csrfA);
assertT10('Honeypot trap emits 403 BOT_ACTIVITY_DETECTED without deleting user',
    $hpCode === 403 && ($hpBody['errorCode'] ?? '') === 'BOT_ACTIVITY_DETECTED',
    "got=$hpCode");

// Missing CSRF on logout rejected 403 and keeps refreshA valid
[$noCsrfOutCode] = $devA('POST', '/api/me.php', ['action' => 'logout', 'refreshToken' => $refreshA], '');
assertT10('Logout without CSRF rejected 403', $noCsrfOutCode === 403, "got=$noCsrfOutCode");

// Device A logout revokes ONLY Device A PHP session + refreshA; Device B stays valid
[$outACode] = $devA('POST', '/api/me.php', ['action' => 'logout', 'refreshToken' => $refreshA], $csrfA);
assertT10('Device A logout returns 200', $outACode === 200, "got=$outACode");

[$meAfterOutA] = $devA('GET', '/api/me.php');
assertT10('Device A GET /api/me.php rejected 401 after logout', $meAfterOutA === 401, "got=$meAfterOutA");

[$refACode] = $rawReq('POST', '/api/session_refresh.php', ['refreshToken' => $refreshA]);
assertT10('Device A revoked refreshToken cannot rotate (401)', $refACode === 401, "got=$refACode");

[$refBCode, , $refBBody] = $rawReq('POST', '/api/session_refresh.php', ['refreshToken' => $refreshB]);
$refreshB2 = (string)($refBBody['refreshToken'] ?? '');
assertT10('Device B refreshToken still rotates (200) while Device A logged out',
    $refBCode === 200 && $refreshB2 !== '' && $refreshB2 !== $refreshB,
    "got=$refBCode");

// 3. Verify 409 escrow blocker keeps Device B session & user intact (via refreshed B2 session)
$refCookies = curl_share_init();
curl_share_setopt($refCookies, CURLSHOPT_SHARE, CURL_LOCK_DATA_COOKIE);
$devA2 = static function (string $method, string $path, ?array $json = null, ?string $csrf = null) use ($base, $refCookies): array {
    $ch = curl_init($base . $path);
    $h = ['User-Agent: UstanomiDeviceB2/1.0'];
    if ($csrf !== null) {
        $h[] = 'X-CSRF-Token: ' . $csrf;
    }
    if ($json !== null) {
        $h[] = 'Content-Type: application/json';
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json, JSON_THROW_ON_ERROR));
    }
    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST  => $method,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_SHARE          => $refCookies,
        CURLOPT_COOKIEFILE     => '',
        CURLOPT_HTTPHEADER     => $h,
        CURLOPT_TIMEOUT        => 20,
    ]);
    $raw = (string)curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$code, $raw, json_decode($raw, true)];
};
[$r2Code, , $r2Body] = $devA2('POST', '/api/session_refresh.php', ['refreshToken' => $refreshB2]);
$refreshB3 = (string)($r2Body['refreshToken'] ?? '');
assertT10('Fresh device B2 session established via session_refresh', $r2Code === 200 && $refreshB3 !== '', "got=$r2Code");
[, , $cB2] = $devA2('GET', '/api/csrf.php');
$csrfA2 = (string)($cB2['csrf_token'] ?? '');
// 3b. Active escrow blocks $devA2 (customer) deletion with 409; $pro already logged in via job_clients.php
$pdo->prepare("INSERT INTO service_requests (request_code,customer_id,master_id,category,city,district,title,description,agreed_amount_cents,escrow_status,created_at,updated_at)
    VALUES ('T10-ESCROW',?,?,'Elektrik','Konya','Meram','Aktif','Açık iş',15000,'WORK_IN_PROGRESS',UTC_TIMESTAMP(),UTC_TIMESTAMP())")
    ->execute([$custId, $pro->id]);
$escrowJobId = (int)$pdo->lastInsertId();

[$blkCode, , $blkBody] = $devA2('POST', '/api/delete_account.php', [], $csrfA2);
assertT10('Active escrow blocks delete_account with 409 ACTIVE_ESCROW_BLOCKS_DELETION',
    $blkCode === 409 && ($blkBody['errorCode'] ?? '') === 'ACTIVE_ESCROW_BLOCKS_DELETION',
    "got=$blkCode");

[$meAfter409] = $devA2('GET', '/api/me.php');
assertT10('Session stays alive after 409 blocker', $meAfter409 === 200, "got=$meAfter409");

// Unpaid released earnings blocks master ($pro) deletion with 409
$pdo->prepare("UPDATE service_requests SET escrow_status = 'CUSTOMER_APPROVED_RELEASED' WHERE id = ?")->execute([$escrowJobId]);
$pdo->prepare("INSERT INTO escrow_transactions (service_request_id, provider, provider_reference, amount_cents, status, created_at)
    VALUES (?, 'FAKE', 'FAKE-T10-UNPAID', 15000, 'RELEASED_TO_MASTER', UTC_TIMESTAMP())")
    ->execute([$escrowJobId]);
$txId = (int)$pdo->lastInsertId();

[$unpaidCode, $unpaidBody] = $pro->req('POST', '/api/delete_account.php', []);
assertT10('Unpaid master earnings block delete_account with 409 UNPAID_EARNINGS_BLOCK_DELETION',
    $unpaidCode === 409 && ($unpaidBody['errorCode'] ?? '') === 'UNPAID_EARNINGS_BLOCK_DELETION',
    "got=$unpaidCode");

// Cleanup escrow test rows so customer can now delete cleanly
$pdo->prepare('DELETE FROM escrow_transactions WHERE id = ?')->execute([$txId]);
$pdo->prepare('DELETE FROM service_requests WHERE id = ?')->execute([$escrowJobId]);

// 4. Eligible deletion -> synchronous 200 with NO requestCode / NO HS-*, all sessions revoked, replay blocked
[$delCode, $delRaw, $delBody] = $devA2('POST', '/api/delete_account.php', [], $csrfA2);
assertT10('Eligible delete_account returns 200 ok with NO fake HS-* or requestCode',
    $delCode === 200
    && ($delBody['status'] ?? '') === 'ok'
    && !isset($delBody['requestCode'])
    && !str_contains($delRaw, 'HS-'),
    "got=$delCode raw=$delRaw");

$uRow = $pdo->query("SELECT is_active, deleted_at, full_name FROM users WHERE id = $custId")->fetch(PDO::FETCH_ASSOC);
assertT10('DB users row anonymized and deactivated',
    is_array($uRow)
    && (int)$uRow['is_active'] === 0
    && $uRow['deleted_at'] !== null
    && $uRow['full_name'] === 'Silinmiş Kullanıcı');

$unrevoked = (int)$pdo->query("SELECT COUNT(*) FROM auth_sessions WHERE user_id = $custId AND revoked_at IS NULL")->fetchColumn();
assertT10('All auth_sessions revoked across all devices upon delete_account', $unrevoked === 0, "remaining=$unrevoked");

// Replay attempt with dead session cookie fails CSRF 403, and with fresh guest CSRF fails auth 401 (both idempotent).
[$replayDeadCode] = $devA2('POST', '/api/delete_account.php', [], $csrfA2);
assertT10('Replay POST delete_account with destroyed session rejected 403 CSRF (idempotent)', $replayDeadCode === 403, "got=$replayDeadCode");
[, , $freshGuestCsrf] = $devA2('GET', '/api/csrf.php');
[$replayFreshCode] = $devA2('POST', '/api/delete_account.php', [], (string)($freshGuestCsrf['csrf_token'] ?? ''));
assertT10('Replay POST delete_account with fresh CSRF rejected 401 auth (idempotent)', $replayFreshCode === 401, "got=$replayFreshCode");

[$meDead] = $devA2('GET', '/api/me.php');
assertT10('GET /api/me.php fails 401 after account deletion', $meDead === 401, "got=$meDead");

[$refAfterDelCode] = $rawReq('POST', '/api/session_refresh.php', ['refreshToken' => $refreshB3]);
assertT10('Rotated refresh token B3 fails 401 after delete_account', $refAfterDelCode === 401, "got=$refAfterDelCode");

// 5. ADMIN role exclusion on delete_account (403) reusing $other from job_clients.php
$pdo->prepare("UPDATE users SET role = 'ADMIN' WHERE id = ?")->execute([$other->id]);
[$admDelCode] = $other->req('POST', '/api/delete_account.php', []);
assertT10('ADMIN role excluded from self delete_account (403)', $admDelCode === 403, "got=$admDelCode");

if ($fail > 0) {
    fwrite(STDERR, "$fail T10 HTTP check(s) failed.\n");
    exit(1);
}
echo "ALL_T10_HTTP_E2E_PASS\n";
