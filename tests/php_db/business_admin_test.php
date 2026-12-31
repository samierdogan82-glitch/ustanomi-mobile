<?php
declare(strict_types=1);

/**
 * Admin review of business profiles over real HTTP (api/admin/business.php)
 * against the isolated local e2e database (docs/LOCAL_E2E.md). Creates its
 * own test admins, test owner and test business (names start "E2E"); never
 * touches any other row except reading the profile/lead APIs.
 *
 *   E2E_BASE=http://127.0.0.1:8766 E2E_PHONES=<review phones> E2E_OTP=<code> E2E_TMP=C:/Projeler/.tmp \
 *   DB_NAME=ustanomi_e2e php -d extension=curl tests/php_db/business_admin_test.php
 * Skips cleanly (exit 0) without that setup (expected in CI).
 */

require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/consent.php';
load_env_file(getenv('USTANOMI_ENV_FILE') ?: null);

$base = rtrim((string)getenv('E2E_BASE'), '/');
$dbPort = (string)getenv('DB_PORT');
$dbName = (string)getenv('DB_NAME');
$isolatedPortOk = $dbPort === '3307' || (getenv('USTANOMI_ENV') === 'test'
    && preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', $dbName) === 1
    && (int)$dbPort > 1024 && (int)$dbPort <= 65535);
if (getenv('DB_HOST') !== '127.0.0.1' || !$isolatedPortOk
    || !str_starts_with($dbName, 'ustanomi_e2e')
    || !preg_match('#^http://127\.0\.0\.1:\d+$#', $base) || !function_exists('curl_init')) {
    echo "SKIPPED: needs the isolated local e2e DB + server (expected in CI).\n";
    exit(0);
}
$pdo = db();
$tmp = (string)(getenv('E2E_TMP') ?: sys_get_temp_dir());

$failures = 0;
function check(string $name, bool $ok, string $extra = ''): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($ok || $extra === '' ? '' : "  -> $extra") . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

/** One browser: a cookie jar and, for admins, the X-Admin-CSRF token. */
final class Http
{
    private string $jar;
    public string $csrf = '';

    public function __construct(private string $base, string $tmp)
    {
        $this->jar = (string)tempnam($tmp, 'adm');
    }

    /** @return array{0:int,1:array<string,mixed>,2:string} */
    public function req(string $method, string $path, ?array $json = null, bool $sendCsrf = true, array $headers = []): array
    {
        $ch = curl_init($this->base . $path);
        if ($json !== null) {
            $headers[] = 'Content-Type: application/json';
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json));
        }
        if ($sendCsrf && $this->csrf !== '' && $method === 'POST') {
            $headers[] = 'X-Admin-CSRF: ' . $this->csrf;
        }
        curl_setopt_array($ch, [
            CURLOPT_CUSTOMREQUEST => $method, CURLOPT_RETURNTRANSFER => true,
            CURLOPT_COOKIEJAR => $this->jar, CURLOPT_COOKIEFILE => $this->jar,
            CURLOPT_HTTPHEADER => $headers, CURLOPT_TIMEOUT => 30,
        ]);
        $body = (string)curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        $j = json_decode($body, true);
        return [$code, is_array($j) ? $j : [], $body];
    }
}

/** Test admin with a fresh password + TOTP secret (local DB only). */
function make_admin(PDO $pdo, string $email, string $name, string $role, ?int $linkedUser): array
{
    $password = bin2hex(random_bytes(12));
    $secret = random_bytes(20);
    $pdo->prepare('INSERT INTO admin_users (email, password_hash, full_name, role, totp_secret_enc, totp_enabled, linked_user_id, is_active)
        VALUES (:e, :p, :n, :r, :t, 1, :l, 1)
        ON DUPLICATE KEY UPDATE password_hash = VALUES(password_hash), full_name = VALUES(full_name), role = VALUES(role),
          totp_secret_enc = VALUES(totp_secret_enc), totp_enabled = 1, linked_user_id = VALUES(linked_user_id),
          is_active = 1, failed_login_count = 0, locked_until = NULL')
        ->execute([':e' => $email, ':p' => password_hash($password, PASSWORD_DEFAULT), ':n' => $name, ':r' => $role,
            ':t' => admin_encrypt_totp_secret($secret), ':l' => $linkedUser]);
    $id = (int)$pdo->query('SELECT id FROM admin_users WHERE email = ' . $pdo->quote($email))->fetchColumn();
    return ['id' => $id, 'email' => $email, 'password' => $password, 'secret' => $secret];
}

function admin_login(string $base, string $tmp, array $a): Http
{
    $h = new Http($base, $tmp);
    [$c1] = $h->req('POST', '/api/admin/auth.php', ['action' => 'login', 'email' => $a['email'], 'password' => $a['password']]);
    [$c2] = $h->req('POST', '/api/admin/auth.php', ['action' => 'totp', 'code' => admin_totp_code($a['secret'], time())]);
    [$c3, $me] = $h->req('GET', '/api/admin/auth.php?action=me');
    if ($c1 !== 200 || $c2 !== 200 || $c3 !== 200) {
        throw new RuntimeException("admin login failed ($c1/$c2/$c3) for " . $a['email']);
    }
    $h->csrf = (string)$me['csrf'];
    return $h;
}

function audit_count(PDO $pdo, int $bizId): int
{
    $q = $pdo->prepare('SELECT COUNT(*) FROM admin_audit_log WHERE target_type = "BUSINESS_PROFILE" AND target_id = :t');
    $q->execute([':t' => (string)$bizId]);
    return (int)$q->fetchColumn();
}

// --- fixtures: a test owner (pro) and its PENDING business, made by the CLI
$auditStart = (int)$pdo->query('SELECT COALESCE(MAX(id), 0) FROM admin_audit_log')->fetchColumn();
$run = bin2hex(random_bytes(3));
$pdo->prepare('INSERT INTO users (email, phone, password_hash, full_name, role, is_verified_master, is_active, created_at)
    VALUES (:e, "", :p, :n, "MASTER", 1, 1, UTC_TIMESTAMP())')
    ->execute([':e' => "e2e-owner-$run@ustanomi.test", ':p' => password_hash(bin2hex(random_bytes(8)), PASSWORD_DEFAULT), ':n' => "E2E Sahip $run"]);
$owner = (int)$pdo->lastInsertId();
$handle = "e2ebiz$run";
$pdo->prepare('INSERT INTO pro_social_profiles (user_id, handle, profession_title, cluster_code, city, district) VALUES (:u, :h, "Endüstriyel Mutfak", "HOME_TECH", "Konya", "Merkez")')
    ->execute([':u' => $owner, ':h' => $handle]);
$php = escapeshellarg(PHP_BINARY);
$cliOut = shell_exec($php . ' ' . escapeshellarg(__DIR__ . '/../../scripts/set-business-profile.php')
    . " --user-id=$owner --legal-name=" . escapeshellarg("E2E Test Mutfak Ltd. Şti. $run")
    . ' --brand-mark=' . escapeshellarg('e2e | TEST') . ' --categories=TEA_BOILER,WATER_TREATMENT --website=https://example.com 2>&1');
check('CLI creates the profile as PENDING', str_contains((string)$cliOut, "ok user $owner")
    && $pdo->query("SELECT review_status FROM business_profiles WHERE user_id = $owner")->fetchColumn() === 'PENDING', (string)$cliOut);
check('CLI creation is in the audit log (actor CLI)', (int)$pdo->query("SELECT COUNT(*) FROM admin_audit_log WHERE target_type = 'BUSINESS_PROFILE' AND target_id = '$owner' AND action = 'BUSINESS_CREATED' AND admin_role = 'CLI'")->fetchColumn() === 1);

$super  = make_admin($pdo, 'e2e-super@ustanomi.test', 'E2E Süper Yönetici', 'SUPER_ADMIN', null);
$mod    = make_admin($pdo, 'e2e-mod@ustanomi.test', 'E2E Moderatör', 'MODERATOR', null);
$supp   = make_admin($pdo, 'e2e-support@ustanomi.test', 'E2E Destek', 'SUPPORT', null);
$fin    = make_admin($pdo, 'e2e-finance@ustanomi.test', 'E2E Finans', 'FINANCE', null);
$linked = make_admin($pdo, "e2e-owner-admin-$run@ustanomi.test", 'E2E Sahip Yönetici', 'MODERATOR', $owner);
$S = admin_login($base, $tmp, $super);
$M = admin_login($base, $tmp, $mod);
$P = admin_login($base, $tmp, $supp);
$F = admin_login($base, $tmp, $fin);
$L = admin_login($base, $tmp, $linked);

// --- who may call it
$anon = new Http($base, $tmp);
check('no admin session: list 401', $anon->req('GET', '/api/admin/business.php?action=list')[0] === 401);
check('no admin session: decide 401', $anon->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 1])[0] === 401);
$phones = array_values(array_filter(array_map('trim', explode(',', (string)getenv('E2E_PHONES')))));
$app = new Http($base, $tmp);
[, $csrfJ] = $app->req('GET', '/api/csrf.php');
$appCsrf = ['X-CSRF-Token: ' . (string)($csrfJ['csrf_token'] ?? '')];
$app->req('POST', '/api/send_otp.php', ['phone' => $phones[1], 'purpose' => 'login'], false, $appCsrf);
[$vc, $vj] = $app->req('POST', '/api/verify_otp.php', ['phone' => $phones[1], 'otp' => (string)getenv('E2E_OTP'), 'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION], false, $appCsrf);
check('app user signed in (for the checks below)', $vc === 200 && !empty($vj['verified']));
[, $csrfJ] = $app->req('GET', '/api/csrf.php');
$appCsrf = ['X-CSRF-Token: ' . (string)($csrfJ['csrf_token'] ?? '')];
check('app user session is not an admin session: detail 401', $app->req('GET', "/api/admin/business.php?action=detail&id=$owner")[0] === 401);
check('app user cannot decide', $app->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 1], false, $appCsrf)[0] === 401);
check('SUPPORT role: list 403', $P->req('GET', '/api/admin/business.php?action=list')[0] === 403);
check('SUPPORT role: decide 403, nothing changes', $P->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 1])[0] === 403
    && $pdo->query("SELECT review_status FROM business_profiles WHERE user_id = $owner")->fetchColumn() === 'PENDING');
check('FINANCE role: list 403, decide 403', $F->req('GET', '/api/admin/business.php?action=list')[0] === 403
    && $F->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 1])[0] === 403);
check('admin linked to the owner cannot decide (self-dealing)', $L->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 1])[0] === 403);

// --- list, filter, detail
[$lc, $lj] = $S->req('GET', '/api/admin/business.php?action=list&q=' . rawurlencode("E2E Test Mutfak Ltd. Şti. $run"));
$row = $lj['rows'][0] ?? [];
check('SUPER: list finds it by name', $lc === 200 && ($lj['total'] ?? 0) === 1 && ($row['user_id'] ?? 0) === $owner && $row['status'] === 'PENDING', json_encode($lj));
check('list shows owner, dates, categories, area, version', ($row['owner_handle'] ?? '') === $handle && !empty($row['created_at']) && !empty($row['updated_at'])
    && $row['categories'] === ['TEA_BOILER', 'WATER_TREATMENT'] && $row['service_area'] === 'Türkiye geneli' && $row['version'] === 1);
check('search by owner @handle', ($S->req('GET', '/api/admin/business.php?action=list&q=' . $handle)[1]['total'] ?? 0) === 1);
check('search by owner name', ($M->req('GET', '/api/admin/business.php?action=list&q=' . rawurlencode("E2E Sahip $run"))[1]['total'] ?? 0) === 1);
check('status filter excludes it', ($S->req('GET', '/api/admin/business.php?action=list&status=VERIFIED&q=' . $handle)[1]['total'] ?? 1) === 0);
check('LIKE wildcard is literal', ($S->req('GET', '/api/admin/business.php?action=list&q=%25')[1]['total'] ?? 1) === 0);
check('invalid status filter 422', $S->req('GET', '/api/admin/business.php?action=list&status=HACKED')[0] === 422);
[$dc, $dj] = $S->req('GET', "/api/admin/business.php?action=detail&id=$owner");
check('detail: row, hidden public view, history', $dc === 200 && $dj['public_view'] === null && count($dj['history']) >= 1 && $dj['row']['decisions'] === ['verify', 'needs_info', 'reject']);
check('detail of a missing profile 404', $S->req('GET', '/api/admin/business.php?action=detail&id=99999999')[0] === 404);
[, $pj] = $app->req('GET', '/api/social.php?action=profile&handle=' . $handle);
check('app profile API: PENDING business hidden', array_key_exists('business', $pj['profile'] ?? []) && $pj['profile']['business'] === null);

// --- bad requests write nothing
$before = audit_count($pdo, $owner);
check('missing CSRF header 403', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 1], false)[0] === 403);
check('client "verified" status is not a decision (422)', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verified', 'verified' => true, 'version' => 1])[0] === 422);
check('missing version 422', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify'])[0] === 422);
check('non-numeric id 422', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => 'abc', 'decision' => 'verify', 'version' => 1])[0] === 422);
check('unknown profile 404', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => 99999999, 'decision' => 'verify', 'version' => 1])[0] === 404);
check('reject without a reason 422', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'reject', 'version' => 1, 'reason' => 'kısa'])[0] === 422);
check('stale version 409 (nothing written)', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 7])[0] === 409);
check('invalid transition 409 (PENDING -> disable)', $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'disable', 'version' => 1, 'reason' => 'geçersiz geçiş denemesi'])[0] === 409);
check('no audit row and no change from any of these', audit_count($pdo, $owner) === $before
    && $pdo->query("SELECT CONCAT(review_status, version) FROM business_profiles WHERE user_id = $owner")->fetchColumn() === 'PENDING1');

// --- needs info, then verify; repeat is idempotent
[$c, $j] = $M->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'needs_info', 'version' => 1, 'reason' => 'Vergi levhası eksik, yükleyin.']);
check('MODERATOR: needs_info', $c === 200 && $j['status'] === 'NEEDS_INFO' && $j['version'] === 2);
[$c, $j] = $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 2]);
check('SUPER: verify', $c === 200 && $j['status'] === 'VERIFIED' && $j['unchanged'] === false);
$afterVerify = audit_count($pdo, $owner);
[$c, $j] = $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => 2]);
check('repeat verify: success, unchanged, no second audit row', $c === 200 && $j['unchanged'] === true && audit_count($pdo, $owner) === $afterVerify);
[, $pj] = $app->req('GET', '/api/social.php?action=profile&handle=' . $handle);
$pb = $pj['profile']['business'] ?? null;
check('app profile API: now visible, brand mark still a draft', is_array($pb) && $pb['legalName'] === "E2E Test Mutfak Ltd. Şti. $run" && $pb['brandMark'] === null);
$S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'approve_brand', 'version' => 3, 'reason' => 'Test markası onaylandı (e2e).']);
[, $pj] = $app->req('GET', '/api/social.php?action=profile&handle=' . $handle);
check('approve_brand: mark shown on the app profile', ($pj['profile']['business']['brandMark'] ?? null) === 'e2e | TEST');

// --- two admins at once: the later, stale write is refused
[, $sv] = $S->req('GET', "/api/admin/business.php?action=detail&id=$owner");
$seen = (int)$sv['row']['version'];
[$c1] = $M->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'disable', 'version' => $seen, 'reason' => 'Şikâyet incelemesi sürüyor.']);
[$c2, $j2] = $S->req('POST', '/api/admin/business.php', ['action' => 'update', 'id' => $owner, 'version' => $seen, 'reason' => 'Unvan düzeltmesi (eski sürümden).',
    'legal_name' => 'Üzerine yazılmamalı', 'brand_mark' => 'e2e | TEST', 'categories' => ['TEA_BOILER'], 'service_area' => 'Konya', 'website_url' => '']);
check('first admin disables', $c1 === 200);
check('second admin with the old version gets 409 STALE and the current state', $c2 === 409 && ($j2['error'] ?? '') === 'STALE' && ($j2['current']['status'] ?? '') === 'DISABLED');
check('stale write did not land', $pdo->query("SELECT legal_name FROM business_profiles WHERE user_id = $owner")->fetchColumn() === "E2E Test Mutfak Ltd. Şti. $run");
[, $pj] = $app->req('GET', '/api/social.php?action=profile&handle=' . $handle);
check('app profile API: disabled business hidden again', array_key_exists('business', $pj['profile'] ?? []) && $pj['profile']['business'] === null);

// --- corrections
[, $dv] = $S->req('GET', "/api/admin/business.php?action=detail&id=$owner");
$v = (int)$dv['row']['version'];
check('update: http store link refused', $S->req('POST', '/api/admin/business.php', ['action' => 'update', 'id' => $owner, 'version' => $v, 'reason' => 'Bağlantı düzeltmesi yapılıyor.',
    'legal_name' => 'X', 'brand_mark' => 'Y', 'categories' => ['TEA_BOILER'], 'service_area' => 'Konya', 'website_url' => 'http://insecure.example'])[0] === 422);
check('update: no valid category refused', $S->req('POST', '/api/admin/business.php', ['action' => 'update', 'id' => $owner, 'version' => $v, 'reason' => 'Kategori düzeltmesi yapılıyor.',
    'legal_name' => 'X', 'brand_mark' => 'Y', 'categories' => ['PRICE'], 'service_area' => 'Konya', 'website_url' => ''])[0] === 422);
[$c, $j] = $S->req('POST', '/api/admin/business.php', ['action' => 'update', 'id' => $owner, 'version' => $v, 'reason' => 'Marka işareti yazımı düzeltildi.',
    'legal_name' => "E2E Test Mutfak Ltd. Şti. $run", 'brand_mark' => 'e2e | TEST 2', 'categories' => ['TEA_BOILER', 'SPARE_PARTS'], 'service_area' => 'Türkiye geneli', 'website_url' => 'https://example.com']);
$r = $pdo->query("SELECT brand_mark, brand_mark_approved, categories_json, review_status FROM business_profiles WHERE user_id = $owner")->fetch();
check('update stored; a changed brand mark loses its approval; status unchanged', $c === 200 && $r['brand_mark'] === 'e2e | TEST 2'
    && (int)$r['brand_mark_approved'] === 0 && json_decode($r['categories_json'], true) === ['TEA_BOILER', 'SPARE_PARTS'] && $r['review_status'] === 'DISABLED');
check('<script> in a field is stored as text', $S->req('POST', '/api/admin/business.php', ['action' => 'update', 'id' => $owner, 'version' => $j['version'] ?? 0, 'reason' => 'Girdi güvenliği denemesi.',
    'legal_name' => '<script>alert(1)</script> Ltd', 'brand_mark' => 'e2e | TEST 2', 'categories' => ['TEA_BOILER'], 'service_area' => 'Türkiye geneli', 'website_url' => ''])[0] === 200
    && $pdo->query("SELECT legal_name FROM business_profiles WHERE user_id = $owner")->fetchColumn() === '<script>alert(1)</script> Ltd');

// --- history: right admin, right business, reasons, before/after
[, $hj] = $S->req('GET', "/api/admin/business.php?action=detail&id=$owner");
$byAction = [];
foreach ($hj['history'] as $h) {
    $byAction[$h['action']][] = $h;
}
$ni = $byAction['BUSINESS_NEEDS_INFO'][0] ?? [];
$dis = $byAction['BUSINESS_DISABLE'][0] ?? [];
check('history: needs_info by the moderator with its reason', ($ni['admin_name'] ?? '') === 'E2E Moderatör' && $ni['reason'] === 'Vergi levhası eksik, yükleyin.'
    && $ni['before']['status'] === 'PENDING' && $ni['after']['status'] === 'NEEDS_INFO');
check('history: verify by the super admin', ($byAction['BUSINESS_VERIFY'][0]['admin_name'] ?? '') === 'E2E Süper Yönetici' && count($byAction['BUSINESS_VERIFY']) === 1);
check('history: disable VERIFIED -> DISABLED', ($dis['before']['status'] ?? '') === 'VERIFIED' && ($dis['after']['status'] ?? '') === 'DISABLED');
check('history: corrections logged', count($byAction['BUSINESS_UPDATED'] ?? []) === 2, 'got ' . count($byAction['BUSINESS_UPDATED'] ?? []));
$ids = $pdo->query("SELECT DISTINCT target_id FROM admin_audit_log WHERE action LIKE 'BUSINESS_%' AND admin_user_id IN ({$super['id']}, {$mod['id']}) AND id > $auditStart")->fetchAll(PDO::FETCH_COLUMN);
check('these decisions are tied to this business only', $ids === [(string)$owner], json_encode($ids));
[$vc2, $vj2] = $S->req('GET', '/api/admin/audit.php?action=verify_chain');
check('audit hash chain still verifies', $vc2 === 200 && ($vj2['intact'] ?? false) === true, substr(json_encode($vj2), 0, 200));

// --- decision fields from the client are ignored by corrections
$cur = $pdo->query("SELECT review_status, reviewed_by_admin_id, version, brand_mark_approved FROM business_profiles WHERE user_id = $owner")->fetch();
[$c, $j] = $S->req('POST', '/api/admin/business.php', ['action' => 'update', 'id' => $owner, 'version' => (int)$cur['version'], 'reason' => 'Alan enjeksiyonu denemesi.',
    'legal_name' => '<script>alert(1)</script> Ltd', 'brand_mark' => 'e2e | TEST 2', 'categories' => ['TEA_BOILER'], 'service_area' => 'Türkiye geneli', 'website_url' => '',
    'review_status' => 'VERIFIED', 'verified' => true, 'reviewed_by_admin_id' => 1, 'brand_mark_approved' => 1, 'user_id' => 1, 'version_override' => 99]);
$aft = $pdo->query("SELECT review_status, reviewed_by_admin_id, version, brand_mark_approved FROM business_profiles WHERE user_id = $owner")->fetch();
check('update ignores review_status / verified / reviewer / brand approval sent by the client', $c === 200
    && $aft['review_status'] === $cur['review_status'] && $aft['reviewed_by_admin_id'] === $cur['reviewed_by_admin_id']
    && $aft['brand_mark_approved'] === $cur['brand_mark_approved'], json_encode([$c, $j, $cur, $aft]));

// --- an audit failure leaves no half-applied decision (isolated DB trigger)
$pdo->exec('DROP TRIGGER IF EXISTS e2e_force_audit_fail');
$pdo->exec("CREATE TRIGGER e2e_force_audit_fail BEFORE INSERT ON admin_audit_log FOR EACH ROW
    BEGIN IF NEW.reason = 'E2E zorla denetim hatası' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'forced'; END IF; END");
try {
    $st = $pdo->query("SELECT review_status, version FROM business_profiles WHERE user_id = $owner")->fetch();
    $n0 = audit_count($pdo, $owner);
    [$c] = $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'reopen', 'version' => (int)$st['version'], 'reason' => 'E2E zorla denetim hatası']);
    $st2 = $pdo->query("SELECT review_status, version FROM business_profiles WHERE user_id = $owner")->fetch();
    check('audit insert fails -> request fails, status/version unchanged, no audit row', $c >= 500 && $st2 == $st && audit_count($pdo, $owner) === $n0, "$c " . json_encode([$st, $st2]));
} finally {
    $pdo->exec('DROP TRIGGER IF EXISTS e2e_force_audit_fail');
}

// --- brand approval and its withdrawal reach the app profile API
$v = (int)$pdo->query("SELECT version FROM business_profiles WHERE user_id = $owner")->fetchColumn();
$S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'reopen', 'version' => $v, 'reason' => 'Yeniden inceleme (e2e).']);
$S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'verify', 'version' => $v + 1]);
$S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'approve_brand', 'version' => $v + 2, 'reason' => 'Test markası onayı (e2e).']);
[, $pj] = $app->req('GET', '/api/social.php?action=profile&handle=' . $handle);
check('re-verified + brand approved: mark published', ($pj['profile']['business']['brandMark'] ?? null) === 'e2e | TEST 2');
[$c] = $S->req('POST', '/api/admin/business.php', ['action' => 'decide', 'id' => $owner, 'decision' => 'withdraw_brand', 'version' => $v + 3, 'reason' => 'Marka onayı geri alındı (e2e).']);
[, $pj] = $app->req('GET', '/api/social.php?action=profile&handle=' . $handle);
check('withdraw_brand: mark gone from the app profile, legal name stays', $c === 200 && array_key_exists('brandMark', $pj['profile']['business'] ?? [])
    && $pj['profile']['business']['brandMark'] === null && $pj['profile']['business']['legalName'] === '<script>alert(1)</script> Ltd');

// --- existing business + request flow untouched
$mes = $pdo->query("SELECT p.handle FROM business_profiles b JOIN pro_social_profiles p ON p.user_id = b.user_id WHERE b.user_id <> $owner AND b.review_status = 'VERIFIED' LIMIT 1")->fetchColumn();
if (is_string($mes)) {
    [, $mj] = $app->req('GET', '/api/social.php?action=profile&handle=' . $mes);
    check('other verified business still public (brand mark draft after migration)', is_array($mj['profile']['business'] ?? null) && $mj['profile']['business']['brandMark'] === null);
    [$lc2, $lj2] = $app->req('POST', '/api/leads.php', ['serviceTitle' => 'E2E servis talebi', 'category' => 'Su Arıtma', 'city' => 'Konya',
        'details' => 'Yerel test: arıtma cihazı bakımı istiyorum.', 'urgency' => 'Bu Hafta İçinde', 'targetProUserId' => (int)$pdo->query("SELECT user_id FROM pro_social_profiles WHERE handle = " . $pdo->quote($mes))->fetchColumn()], false, $appCsrf);
    check('direct-hire service request still works', $lc2 === 201 && (int)($lj2['lead']['leadId'] ?? 0) > 0, "$lc2");
} else {
    echo "SKIP other business checks (no other verified business in this DB)\n";
}

echo PHP_EOL . ($failures === 0 ? 'all passed' : "$failures failed") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
