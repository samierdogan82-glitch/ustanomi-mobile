<?php
declare(strict_types=1);

require_once __DIR__ . '/../sms/http.php';

/**
 * Sign in with Apple: verify the identity token (a JWT) the app received from
 * Apple. Only RS256 with a key from Apple's JWKS is accepted; issuer, audience
 * (our bundle ID), expiry and the server-issued nonce are all checked. Errors
 * are bare codes (RuntimeException message) and never echo token contents.
 */

const APPLE_ISSUER = 'https://appleid.apple.com';
const APPLE_JWKS_URL = 'https://appleid.apple.com/auth/keys';
const APPLE_JWKS_CACHE_SECONDS = 21600;
const APPLE_CLOCK_SKEW_SECONDS = 60;

/**
 * @param array{keys?: list<array<string, mixed>>} $jwks
 * @return array{sub: string, email: ?string, email_verified: bool, is_private_email: bool}
 */
function apple_verify_identity_token(string $jwt, string $expectedAudience, array $jwks, string $serverNonce, int $now): array
{
    $parts = explode('.', $jwt);
    if (count($parts) !== 3) {
        throw new RuntimeException('APPLE_TOKEN_FORMAT');
    }
    $header = json_decode(apple_b64url_decode($parts[0]), true);
    $claims = json_decode(apple_b64url_decode($parts[1]), true);
    if (!is_array($header) || !is_array($claims)) {
        throw new RuntimeException('APPLE_TOKEN_FORMAT');
    }
    if (($header['alg'] ?? '') !== 'RS256') {
        throw new RuntimeException('APPLE_TOKEN_ALG');
    }

    $pem = null;
    foreach ($jwks['keys'] ?? [] as $jwk) {
        if (is_array($jwk) && ($jwk['kid'] ?? null) === ($header['kid'] ?? '') && ($jwk['kty'] ?? '') === 'RSA'
            && is_string($jwk['n'] ?? null) && is_string($jwk['e'] ?? null)) {
            $pem = apple_rsa_public_pem(apple_b64url_decode($jwk['n']), apple_b64url_decode($jwk['e']));
            break;
        }
    }
    if ($pem === null) {
        throw new RuntimeException('APPLE_TOKEN_KEY_UNKNOWN');
    }
    if (openssl_verify($parts[0] . '.' . $parts[1], apple_b64url_decode($parts[2]), $pem, OPENSSL_ALGO_SHA256) !== 1) {
        throw new RuntimeException('APPLE_TOKEN_SIGNATURE');
    }

    if (($claims['iss'] ?? '') !== APPLE_ISSUER) {
        throw new RuntimeException('APPLE_TOKEN_ISS');
    }
    if ($expectedAudience === '' || ($claims['aud'] ?? '') !== $expectedAudience) {
        throw new RuntimeException('APPLE_TOKEN_AUD');
    }
    if (!is_int($claims['exp'] ?? null) || $claims['exp'] <= $now) {
        throw new RuntimeException('APPLE_TOKEN_EXPIRED');
    }
    if (!is_int($claims['iat'] ?? null) || $claims['iat'] > $now + APPLE_CLOCK_SKEW_SECONDS) {
        throw new RuntimeException('APPLE_TOKEN_IAT');
    }
    $sub = $claims['sub'] ?? '';
    if (!is_string($sub) || $sub === '' || strlen($sub) > 255) {
        throw new RuntimeException('APPLE_TOKEN_SUB');
    }
    if ($serverNonce === '' || !is_string($claims['nonce'] ?? null) || !hash_equals(hash('sha256', $serverNonce), $claims['nonce'])) {
        throw new RuntimeException('APPLE_TOKEN_NONCE');
    }

    $email = is_string($claims['email'] ?? null) && $claims['email'] !== '' ? mb_substr($claims['email'], 0, 190) : null;
    return [
        'sub'              => $sub,
        'email'            => $email,
        'email_verified'   => apple_claim_bool($claims['email_verified'] ?? false),
        'is_private_email' => apple_claim_bool($claims['is_private_email'] ?? false),
    ];
}

/** Apple's JWKS, cached on disk; a cache miss or unknown kid triggers one refetch. */
function apple_jwks(bool $forceRefresh = false): array
{
    $cache = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'ustanomi_apple_jwks.json';
    if (!$forceRefresh && is_file($cache) && time() - (int)filemtime($cache) < APPLE_JWKS_CACHE_SECONDS) {
        $cached = json_decode((string)file_get_contents($cache), true);
        if (is_array($cached) && isset($cached['keys'])) {
            return $cached;
        }
    }
    $body = sms_http_exec(APPLE_JWKS_URL, null);
    $jwks = $body !== null ? json_decode($body, true) : null;
    if (!is_array($jwks) || !is_array($jwks['keys'] ?? null) || $jwks['keys'] === []) {
        throw new RuntimeException('APPLE_JWKS_UNAVAILABLE');
    }
    @file_put_contents($cache, $body, LOCK_EX);
    return $jwks;
}

function apple_claim_bool(mixed $v): bool
{
    return $v === true || $v === 'true';
}

function apple_b64url_decode(string $s): string
{
    $decoded = base64_decode(strtr($s, '-_', '+/') . str_repeat('=', (4 - strlen($s) % 4) % 4), true);
    return $decoded === false ? '' : $decoded;
}

/** DER-encode an RSA public key (modulus, exponent) as a PEM SubjectPublicKeyInfo. */
function apple_rsa_public_pem(string $modulus, string $exponent): ?string
{
    if ($modulus === '' || $exponent === '') {
        return null;
    }
    $int = static fn(string $b): string => "\x02" . apple_der_len(strlen($b = (ord($b[0]) > 0x7f ? "\x00" . $b : $b))) . $b;
    $rsaKey = "\x30" . apple_der_len(strlen($body = $int($modulus) . $int($exponent))) . $body;
    $algorithm = "\x30\x0d\x06\x09\x2a\x86\x48\x86\xf7\x0d\x01\x01\x01\x05\x00";
    $bitString = "\x03" . apple_der_len(strlen($rsaKey) + 1) . "\x00" . $rsaKey;
    $spki = "\x30" . apple_der_len(strlen($algorithm . $bitString)) . $algorithm . $bitString;
    return "-----BEGIN PUBLIC KEY-----\n" . chunk_split(base64_encode($spki), 64, "\n") . "-----END PUBLIC KEY-----\n";
}

function apple_der_len(int $len): string
{
    if ($len < 0x80) {
        return chr($len);
    }
    $bytes = ltrim(pack('N', $len), "\x00");
    return chr(0x80 | strlen($bytes)) . $bytes;
}
