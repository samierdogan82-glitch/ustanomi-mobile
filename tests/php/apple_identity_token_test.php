<?php
declare(strict_types=1);

// Run: php tests/php/apple_identity_token_test.php   (exit code 1 on failure)
//
// apple_verify_identity_token() must accept only an RS256 token signed by a
// key in Apple's JWKS, issued by Apple, for our bundle ID, unexpired, carrying
// the nonce this server handed out. Tokens are signed here with a throwaway
// RSA key, so the test needs no network.

require_once __DIR__ . '/../../includes/auth/apple_identity.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

function b64url(string $raw): string
{
    return rtrim(strtr(base64_encode($raw), '+/', '-_'), '=');
}

// Windows PHP builds need an explicit openssl.cnf to generate keys.
$keyOptions = ['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA];
$winConf = dirname(PHP_BINARY) . '/extras/ssl/openssl.cnf';
if (getenv('OPENSSL_CONF') === false && is_file($winConf)) {
    $keyOptions['config'] = $winConf;
}
$key = openssl_pkey_new($keyOptions);
$rsa = openssl_pkey_get_details($key)['rsa'];
$jwks = ['keys' => [['kty' => 'RSA', 'kid' => 'TESTKID', 'use' => 'sig', 'alg' => 'RS256', 'n' => b64url($rsa['n']), 'e' => b64url($rsa['e'])]]];
$otherKey = openssl_pkey_new($keyOptions);

const AUD = 'com.ustanomi.app';
const NOW = 1_800_000_000;
$rawNonce = 'server-issued-nonce-123';

function token(array $claims, $signingKey, array $header = ['alg' => 'RS256', 'kid' => 'TESTKID']): string
{
    $input = b64url(json_encode($header)) . '.' . b64url(json_encode($claims));
    openssl_sign($input, $sig, $signingKey, OPENSSL_ALGO_SHA256);
    return $input . '.' . b64url($sig);
}

function good(array $override = []): array
{
    global $rawNonce;
    return $override + [
        'iss' => 'https://appleid.apple.com',
        'aud' => AUD,
        'exp' => NOW + 600,
        'iat' => NOW - 10,
        'sub' => '001234.abcdef.0001',
        'email' => 'x1y2@privaterelay.appleid.com',
        'email_verified' => 'true',
        'is_private_email' => 'true',
        'nonce' => hash('sha256', $rawNonce),
    ];
}

function rejects(string $jwt, ?array $keys = null, ?string $nonce = null): string
{
    global $jwks, $rawNonce;
    try {
        apple_verify_identity_token($jwt, AUD, $keys ?? $jwks, $nonce ?? $rawNonce, NOW);
        return '';
    } catch (RuntimeException $e) {
        return $e->getMessage();
    }
}

// 1. A valid token yields the stable subject and e-mail.
$claims = apple_verify_identity_token(token(good(), $key), AUD, $jwks, $rawNonce, NOW);
check('valid token: sub returned', ($claims['sub'] ?? '') === '001234.abcdef.0001');
check('valid token: e-mail returned', ($claims['email'] ?? '') === 'x1y2@privaterelay.appleid.com');
check('valid token: private relay flagged', ($claims['is_private_email'] ?? null) === true);

// 2. Each broken property is refused, with a code that names it.
check('signed by another key -> refused', rejects(token(good(), $otherKey)) === 'APPLE_TOKEN_SIGNATURE');
$parts = explode('.', token(good(), $key));
$parts[1] = b64url(json_encode(good(['sub' => 'someone-else'])));
check('tampered payload -> refused', rejects(implode('.', $parts)) === 'APPLE_TOKEN_SIGNATURE');
check('unknown kid -> refused', rejects(token(good(), $key, ['alg' => 'RS256', 'kid' => 'NOPE'])) === 'APPLE_TOKEN_KEY_UNKNOWN');
check('alg none -> refused', rejects(b64url('{"alg":"none","kid":"TESTKID"}') . '.' . b64url(json_encode(good())) . '.') === 'APPLE_TOKEN_ALG');
check('alg HS256 -> refused', rejects(token(good(), $key, ['alg' => 'HS256', 'kid' => 'TESTKID'])) === 'APPLE_TOKEN_ALG');
check('wrong issuer -> refused', rejects(token(good(['iss' => 'https://evil.example']), $key)) === 'APPLE_TOKEN_ISS');
check('wrong audience -> refused', rejects(token(good(['aud' => 'com.other.app']), $key)) === 'APPLE_TOKEN_AUD');
check('expired -> refused', rejects(token(good(['exp' => NOW - 1]), $key)) === 'APPLE_TOKEN_EXPIRED');
check('issued in the future -> refused', rejects(token(good(['iat' => NOW + 3600]), $key)) === 'APPLE_TOKEN_IAT');
check('missing subject -> refused', rejects(token(good(['sub' => '']), $key)) === 'APPLE_TOKEN_SUB');
check('nonce mismatch -> refused', rejects(token(good(), $key), null, 'another-nonce') === 'APPLE_TOKEN_NONCE');
check('empty server nonce -> refused', rejects(token(good(), $key), null, '') === 'APPLE_TOKEN_NONCE');
check('garbage -> refused', rejects('not.a.jwt') !== '');
check('empty JWKS -> refused', rejects(token(good(), $key), ['keys' => []]) === 'APPLE_TOKEN_KEY_UNKNOWN');

// 3. Error codes never echo token contents.
check('error code carries no token data', !str_contains(rejects(token(good(['aud' => 'com.other.app']), $key)), 'com.other.app'));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
