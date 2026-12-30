<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/admin-security.php';
require_once __DIR__ . '/../../includes/otp-login.php';
require_once __DIR__ . '/../../includes/offer-versions.php';
require_once __DIR__ . '/../../includes/crash-reports.php';

function check(string $name, bool $ok): void
{
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        exit(1);
    }
}

foreach (['+90 532 123 45 67', '905321234567', '0(532) 123-45-67', '5321234567'] as $raw) {
    check('canonical TR mobile', otp_mobile_e164($raw) === '+905321234567');
    check('contact text masked', mask_phone_numbers("Montaj $raw") === 'Montaj 0532123****');
}
foreach ([null, [], 5321234567, '', '53212', '053212345678', '++905321234567', '+902121234567',
          '+5321234567', '+15551234567', '+905321234567x', "5321234567\n", '5+321234567'] as $raw) {
    check('invalid OTP destination', otp_mobile_e164($raw) === null);
}

$quote = quote_input(['laborKurus'=>10000,'materialKurus'=>0,'travelKurus'=>0,'taxKurus'=>0,
    'totalKurus'=>10000, 'validHours'=>24, 'kind'=>'FINAL', 'exclusions'=>'Boya 05321234567']);
check('quote text protected on write', $quote['exclusions'] === 'Boya 0532123****');
$view = quote_view(['revision'=>2,'base_revision'=>1,'status'=>'CURRENT','kind'=>'FINAL',
    'valid_until'=>'2030-01-01 10:00:00','labor_kurus'=>10000,'material_kurus'=>0,
    'tax_kurus'=>0,'travel_kurus'=>0,'total_kurus'=>10000,'slot_start'=>null,'slot_end'=>null,
    'decided_at'=>null,'exclusions'=>'0(532) 123-45-67','change_note'=>'Ek raf +905321234567']);
check('historical revision masked on read', $view['changeNote'] === 'Ek raf 0532123****'
    && $view['exclusions'] === '0532123****' && $view['totalKurus'] === 10000);
check('OTP removed from older crash reports', !str_contains(crash_scrub('OTP 123456'), '123456'));

putenv('ADMIN_TOTP_KEY=' . base64_encode(random_bytes(32)));
$tag = admin_login_target(' Test@EXAMPLE.invalid ');
check('admin target opaque and stable', strlen((string)$tag) === 64 && $tag === admin_login_target('test@example.invalid'));
putenv('ADMIN_TOTP_KEY=' . base64_encode(random_bytes(32)));
check('rotation changes pseudonym', $tag !== admin_login_target('test@example.invalid'));
putenv('ADMIN_TOTP_KEY');
$unkeyedTag = admin_login_target(' Test@EXAMPLE.invalid ');
putenv('APP_KEY=temp-app-key-should-not-affect-audit');
putenv('DB_PASS=temp-db-pass-should-not-affect-audit');
$withAppEnvTag = admin_login_target('test@example.invalid');
putenv('APP_KEY');
putenv('DB_PASS');
check('no plaintext fallback and P-2 no APP_KEY/DB_PASS fallback without ADMIN_TOTP_KEY',
    strlen($unkeyedTag) === 64
    && preg_match('/^[a-f0-9]{64}$/', $unkeyedTag) === 1
    && !str_contains($unkeyedTag, 'example')
    && $unkeyedTag === admin_login_target('test@example.invalid')
    && $withAppEnvTag === $unkeyedTag
    && $unkeyedTag !== $tag);

$api = __DIR__ . '/../../api/';
foreach (['me','stories','upload_document','apple_login','send_otp','client_log'] as $name) {
    $src = file_get_contents($api . $name . '.php');
    check("safe audit and log calls $name", !preg_match('/(?:log_security_audit|error_log)\([^;]*(?:getMessage\(|->error\b)/s', $src));
}
$auth = file_get_contents($api . 'auth_kyc.php');
check('no registration, password login or reset write path', !str_contains($auth, 'INSERT INTO users')
    && !str_contains($auth, 'password_reset_tokens') && !str_contains($auth, 'UPDATE users SET password_hash')
    && !str_contains($auth, 'password_verify(') && str_contains($auth, "'login'"));
$verify = file_get_contents($api . 'verify_otp.php');
check('no plaintext OTP session field or oldest account selection', !str_contains($verify, '_otp_verified_phone')
    && !str_contains($verify, 'ORDER BY id ASC') && str_contains($verify, 'PHONE_REVIEW_REQUIRED')
    && str_contains($verify, "log_security_audit('PHONE_REVIEW_REQUIRED', 'LEAD_PHONE'"));

$usersAdmin = file_get_contents($api . 'admin/users.php');
$reviewFn = substr($usersAdmin, (int)strpos($usersAdmin, "action === 'resolve_phone_review'"));
check('N03-DESTEK admin phone review queue and SUPER_ADMIN-gated resolution', str_contains($usersAdmin, "action === 'phone_review_queue'")
    && str_contains($usersAdmin, "'has_phone'")
    && str_contains($reviewFn, "require_admin_permission('users.phone_review')")
    && str_contains($reviewFn, 'account_deletion_blocker(')
    && str_contains($reviewFn, "'ACCOUNT_SUSPENDED'")
    && str_contains($usersAdmin, 'USER_PHONE_REVIEW_VERIFIED')
    && str_contains($usersAdmin, 'USER_PHONE_RELEASED'));
$repair = file_get_contents(__DIR__ . '/../../scripts/repair-otp-verified.php');
check('N03-DESTEK repair CLI is dry-run by default and audits repairs', str_contains($repair, 'PHP_SAPI !== \'cli\'')
    && str_contains($repair, '--apply') && str_contains($repair, 'OTP_VERIFIED_REPAIRED'));

$schemaSql = (string)file_get_contents(__DIR__ . '/../../database/schema.sql');
$dropSubMig = (string)file_get_contents(__DIR__ . '/../../database/migrations/2027_01_18_drop_sub_merchants.sql');
check('S-2 sub_merchants dropped from schema and migration present',
    !str_contains($schemaSql, 'CREATE TABLE IF NOT EXISTS sub_merchants')
    && str_contains($dropSubMig, 'DROP TABLE IF EXISTS sub_merchants'));
