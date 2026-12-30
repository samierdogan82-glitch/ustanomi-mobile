<?php
declare(strict_types=1);

/**
 * Streaming of access-checked files (api/media.php, api/story_media.php):
 * private cache headers, nosniff, a single byte Range. The session lock is
 * released before streaming so a slow download does not block the user's
 * other requests.
 */

require_once __DIR__ . '/stories.php'; // story_byte_range()

function media_not_found(): never
{
    http_response_code(404);
    header('Cache-Control: no-store');
    exit;
}

function media_stream_file(string $path, string $mime): never
{
    if (session_status() === PHP_SESSION_ACTIVE) {
        session_write_close();
    }
    $size = is_file($path) ? (int)filesize($path) : 0;
    if ($size <= 0) {
        media_not_found();
    }
    header('Content-Type: ' . $mime);
    header('Cache-Control: private, no-store');
    header('X-Content-Type-Options: nosniff');
    header('Accept-Ranges: bytes');
    $range = story_byte_range($_SERVER['HTTP_RANGE'] ?? null, $size);
    if ($range === false) {
        http_response_code(416);
        header('Content-Range: bytes */' . $size);
        exit;
    }
    [$start, $end] = $range ?? [0, $size - 1];
    if ($range !== null) {
        http_response_code(206);
        header("Content-Range: bytes $start-$end/$size");
    }
    header('Content-Length: ' . ($end - $start + 1));
    $fh = fopen($path, 'rb');
    if ($fh === false) {
        media_not_found();
    }
    fseek($fh, $start);
    $left = $end - $start + 1;
    while ($left > 0 && !feof($fh)) {
        $chunk = fread($fh, min(65536, $left));
        if ($chunk === false) {
            break;
        }
        echo $chunk;
        $left -= strlen($chunk);
    }
    fclose($fh);
    exit;
}

/**
 * Who may open a stored document (uploaded_documents):
 *  - LEAD_PHOTO: whoever may see the lead (lead_visible_to)
 *  - DAMAGE_REPORT: the job's customer or pro
 *  - KYC (ID_CARD, CERTIFICATE, KYC_DOCUMENT) and anything else: nobody here
 *    (the admin panel serves those through api/admin/kyc.php)
 * @param array<string,mixed> $doc  uploaded_documents row
 * @param array<string,mixed>|null $lead  leads row for LEAD_PHOTO
 * @param array<string,mixed>|null $job   service_requests row for DAMAGE_REPORT
 */
function document_media_allowed(array $doc, ?array $lead, ?array $job, int $viewer, string $role): bool
{
    if ($viewer <= 0) {
        return false;
    }
    $cat = (string)($doc['doc_category'] ?? '');
    if ($cat === 'LEAD_PHOTO') {
        return $lead !== null && lead_visible_to($lead, $viewer, $role);
    }
    if ($cat === 'DAMAGE_REPORT') {
        return $job !== null
            && ((int)$job['customer_id'] === $viewer || (int)($job['master_id'] ?? 0) === $viewer);
    }
    return false;
}
