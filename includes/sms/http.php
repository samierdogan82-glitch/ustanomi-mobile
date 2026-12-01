<?php
declare(strict_types=1);

/**
 * Thin cURL wrappers so sender classes stay unit-testable: request *building*
 * (buildRequest()) is pure and tested without a network call; only this file
 * ever calls curl_exec().
 */

/** GET with query params appended; null return means the request failed. */
function sms_http_get(string $url, array $query): ?string
{
    return sms_http_exec($url . '?' . http_build_query($query), null);
}

/** POST with a raw JSON body; null return means the request failed. */
function sms_http_post(string $url, string $jsonBody): ?string
{
    return sms_http_exec($url, $jsonBody);
}

function sms_http_exec(string $url, ?string $jsonBody): ?string
{
    $ch = curl_init($url);
    if ($ch === false) {
        return null;
    }
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CONNECTTIMEOUT => 5,
        CURLOPT_TIMEOUT        => 10,
    ]);
    if ($jsonBody !== null) {
        curl_setopt($ch, CURLOPT_POST, true);
        curl_setopt($ch, CURLOPT_POSTFIELDS, $jsonBody);
        curl_setopt($ch, CURLOPT_HTTPHEADER, ['Content-Type: application/json']);
    }
    $result = curl_exec($ch);
    $failed = $result === false || curl_errno($ch) !== 0;
    curl_close($ch);
    return $failed ? null : (string)$result;
}
