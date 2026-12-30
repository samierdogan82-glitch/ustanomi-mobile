<?php
declare(strict_types=1);

// Run: php tests/php/gateway_factory_guard_test.php   (exit code 1 on failure)
//
// FakeGateway fail-closed guard (no APP_ENV/IS_PRODUCTION distinction exists
// in this project, so the rule is "no explicit opt-in -> refuse", not
// "production -> refuse"). See docs/ILERLEME.md G9/G10 and
// docs/YAYIN_HAZIRLIK_RAPORU.md.

require_once __DIR__ . '/../../includes/payments/gateway_factory.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

/** Runs $fn with ALLOW_FAKE_GATEWAY/USTANOMI_PAYMENT_PROVIDER set exactly as given (unset when null), restores both afterwards. */
function with_env(?string $allowFakeGateway, ?string $paymentProvider, Closure $fn): mixed
{
    $prevAllow = getenv('ALLOW_FAKE_GATEWAY');
    $prevProvider = getenv('USTANOMI_PAYMENT_PROVIDER');
    if ($allowFakeGateway === null) {
        putenv('ALLOW_FAKE_GATEWAY');
    } else {
        putenv("ALLOW_FAKE_GATEWAY=$allowFakeGateway");
    }
    if ($paymentProvider === null) {
        putenv('USTANOMI_PAYMENT_PROVIDER');
    } else {
        putenv("USTANOMI_PAYMENT_PROVIDER=$paymentProvider");
    }
    try {
        return $fn();
    } finally {
        $prevAllow === false ? putenv('ALLOW_FAKE_GATEWAY') : putenv("ALLOW_FAKE_GATEWAY=$prevAllow");
        $prevProvider === false ? putenv('USTANOMI_PAYMENT_PROVIDER') : putenv("USTANOMI_PAYMENT_PROVIDER=$prevProvider");
    }
}

/** True if calling $fn() throws (any Throwable); false if it returns normally. */
function throws(Closure $fn): bool
{
    try {
        $fn();
        return false;
    } catch (Throwable $e) {
        return true;
    }
}

// 1. ALLOW_FAKE_GATEWAY tanımsız + provider 'fake' (varsayılan) -> hata
check(
    '1) ALLOW_FAKE_GATEWAY unset + default provider -> throws',
    with_env(null, null, static fn() => throws(static fn() => payment_gateway_from_env()))
);

// 2. ALLOW_FAKE_GATEWAY=1 + provider 'fake' -> FakeGateway
check(
    "2) ALLOW_FAKE_GATEWAY=1 + provider 'fake' -> FakeGateway",
    with_env('1', 'fake', static fn() => payment_gateway_from_env() instanceof FakeGateway)
);

// 3. ALLOW_FAKE_GATEWAY=0 + provider 'fake' -> hata
check(
    "3) ALLOW_FAKE_GATEWAY=0 + provider 'fake' -> throws",
    with_env('0', 'fake', static fn() => throws(static fn() => payment_gateway_from_env()))
);

// 4. ALLOW_FAKE_GATEWAY=1 + provider 'iyzico' -> hata (implement edilmedi, fake'e düşmez)
check(
    "4) ALLOW_FAKE_GATEWAY=1 + provider 'iyzico' -> throws (no silent fallback to fake)",
    with_env('1', 'iyzico', static fn() => throws(static fn() => payment_gateway_from_env()))
);

// 5. ALLOW_FAKE_GATEWAY=1 + provider boş/yanlış yazım -> hata
check(
    '5a) ALLOW_FAKE_GATEWAY=1 + empty provider -> throws',
    with_env('1', null, static fn() => throws(static fn() => payment_gateway_from_env('')))
);
check(
    "5b) ALLOW_FAKE_GATEWAY=1 + typo'd provider -> throws",
    with_env('1', null, static fn() => throws(static fn() => payment_gateway_from_env('fakee')))
);

// 6. ALLOW_FAKE_GATEWAY='true' / 'yes' / ' 1 ' -> hata (yalnızca tam "1" kabul)
check(
    "6a) ALLOW_FAKE_GATEWAY='true' -> throws (not the literal \"1\")",
    with_env('true', 'fake', static fn() => throws(static fn() => payment_gateway_from_env()))
);
check(
    "6b) ALLOW_FAKE_GATEWAY='yes' -> throws",
    with_env('yes', 'fake', static fn() => throws(static fn() => payment_gateway_from_env()))
);
check(
    "6c) ALLOW_FAKE_GATEWAY=' 1 ' (padded) -> throws",
    with_env(' 1 ', 'fake', static fn() => throws(static fn() => payment_gateway_from_env()))
);

// 7. Hata mesajı/istisnası env değerlerini veya gizli bilgi içermez.
$errorMessage = with_env(null, null, static function (): string {
    try {
        payment_gateway_from_env();
        return '';
    } catch (Throwable $e) {
        return $e->getMessage();
    }
});
check('7) error message is non-empty', $errorMessage !== '');
check('7) error message does not leak ALLOW_FAKE_GATEWAY', !str_contains($errorMessage, 'ALLOW_FAKE_GATEWAY'));
check('7) error message does not leak USTANOMI_PAYMENT_PROVIDER', !str_contains($errorMessage, 'USTANOMI_PAYMENT_PROVIDER'));
check('7) error message does not leak any env value (fake/iyzico/0/1/true/yes)', (bool)preg_match('/^[A-Z_]+$/', $errorMessage));

// 8. BOM kontrolü: gateway_factory.php ve bu test dosyasının ilk 3 baytı EF BB BF değil.
$bom = "\xEF\xBB\xBF";
$factorySrc = (string)file_get_contents(__DIR__ . '/../../includes/payments/gateway_factory.php');
$selfSrc = (string)file_get_contents(__FILE__);
check('8) gateway_factory.php has no UTF-8 BOM', !str_starts_with($factorySrc, $bom));
check('8) this test file has no UTF-8 BOM', !str_starts_with($selfSrc, $bom));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
