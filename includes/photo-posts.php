<?php
declare(strict_types=1);

// Photo posts (talent_posts.media_type = 'PHOTO', talent_post_photos).
// Upload checks are pure and DB-free; see tests/php/photo_posts_test.php.

require_once __DIR__ . '/video-upload.php';
require_once __DIR__ . '/avatar.php';

const USTANOMI_PHOTO_MAX_COUNT = 10;
const USTANOMI_PHOTO_MAX_BYTES = 12 * 1024 * 1024;
const USTANOMI_PHOTO_MAX_SIDE  = 1440;
const USTANOMI_PHOTO_DIR       = 'photos';

/**
 * $_FILES['photos'] (PHP's column layout for photos[]) -> list of
 * single-file arrays in field order. Throws when there are none or too many.
 * @return list<array{name:string,type:string,tmp_name:string,error:int,size:int}>
 */
function normalize_photo_files(mixed $files): array
{
    if (!is_array($files) || !isset($files['tmp_name'])) {
        throw new RuntimeException('Lütfen en az bir fotoğraf seçin.');
    }
    if (!is_array($files['tmp_name'])) {
        $files = [
            'name' => [$files['name'] ?? ''], 'type' => [$files['type'] ?? ''],
            'tmp_name' => [$files['tmp_name']], 'error' => [$files['error'] ?? UPLOAD_ERR_NO_FILE],
            'size' => [$files['size'] ?? 0],
        ];
    }
    $keys = array_keys($files['tmp_name']);
    // photos[0], photos[1] ... keep the user's order.
    sort($keys, SORT_NUMERIC);
    $out = [];
    foreach ($keys as $k) {
        if (is_array($files['tmp_name'][$k])) {
            throw new RuntimeException('Geçersiz fotoğraf listesi.');
        }
        if ((int)($files['error'][$k] ?? UPLOAD_ERR_NO_FILE) === UPLOAD_ERR_NO_FILE) {
            continue;
        }
        $out[] = [
            'name'     => (string)($files['name'][$k] ?? ''),
            'type'     => (string)($files['type'][$k] ?? ''),
            'tmp_name' => (string)$files['tmp_name'][$k],
            'error'    => (int)($files['error'][$k] ?? UPLOAD_ERR_NO_FILE),
            'size'     => (int)($files['size'][$k] ?? 0),
        ];
    }
    if ($out === []) {
        throw new RuntimeException('Lütfen en az bir fotoğraf seçin.');
    }
    if (count($out) > USTANOMI_PHOTO_MAX_COUNT) {
        throw new RuntimeException('En fazla ' . USTANOMI_PHOTO_MAX_COUNT . ' fotoğraf paylaşabilirsiniz.');
    }
    return $out;
}

/**
 * One uploaded photo: upload error, size, magic bytes and finfo must agree.
 * Returns the raw bytes for re-encoding. Throws RuntimeException (Turkish).
 */
function validate_uploaded_photo(array $file, int $position): string
{
    $label = ($position + 1) . '. fotoğraf';
    $error = (int)($file['error'] ?? UPLOAD_ERR_NO_FILE);
    if ($error !== UPLOAD_ERR_OK) {
        throw new RuntimeException($label . ': ' . upload_error_message($error));
    }
    $tmp = (string)($file['tmp_name'] ?? '');
    if ($tmp === '' || !is_uploaded_file($tmp)) {
        throw new RuntimeException('Geçersiz dosya yükleme kaynağı.');
    }
    $size = (int)filesize($tmp);
    if ($size <= 0 || $size > USTANOMI_PHOTO_MAX_BYTES) {
        throw new RuntimeException($label . ' en fazla 12 MB olabilir.');
    }
    $bytes = (string)file_get_contents($tmp);
    $detected = detect_image_type(substr($bytes, 0, 12));
    if ($detected === null) {
        throw new RuntimeException($label . ' JPEG, PNG veya WebP olmalıdır.');
    }
    $finfo = (string)(new finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
    if ($finfo !== $detected['mime']) {
        throw new RuntimeException($label . ' dosya türüyle uyuşmuyor.');
    }
    return $bytes;
}

/** Public URL of a stored photo, or null for anything that is not ours. */
function photo_public_url(?string $file): ?string
{
    if ($file === null || preg_match('/^[a-f0-9]{32}\.jpg$/', $file) !== 1) {
        return null;
    }
    return uploads_public_base() . '/uploads/' . USTANOMI_PHOTO_DIR . '/' . $file;
}

/**
 * Photo URLs per post id, in order, for the given post rows (one query).
 * @param list<int> $postIds
 * @return array<int, list<string>>
 */
function photo_urls_by_post(PDO $pdo, array $postIds): array
{
    $postIds = array_values(array_unique(array_filter(array_map('intval', $postIds), static fn(int $i): bool => $i > 0)));
    if ($postIds === []) {
        return [];
    }
    $in   = implode(',', array_fill(0, count($postIds), '?'));
    $stmt = $pdo->prepare("SELECT talent_post_id, filename FROM talent_post_photos
                           WHERE talent_post_id IN ($in) ORDER BY talent_post_id, position");
    $stmt->execute($postIds);
    $out = [];
    foreach ($stmt->fetchAll() as $r) {
        $url = photo_public_url((string)$r['filename']);
        if ($url !== null) {
            $out[(int)$r['talent_post_id']][] = $url;
        }
    }
    return $out;
}

/**
 * Adds 'mediaType' and 'photos' to API post rows ($rows[i]['id'] is the post
 * id, $types[id] its media_type). Video posts get an empty list.
 * @param list<array<string,mixed>> $rows
 * @param array<int,string> $types
 * @return list<array<string,mixed>>
 */
function with_post_photos(PDO $pdo, array $rows, array $types): array
{
    $photoIds = [];
    foreach ($types as $id => $t) {
        if ($t === 'PHOTO') {
            $photoIds[] = (int)$id;
        }
    }
    $urls = photo_urls_by_post($pdo, $photoIds);
    foreach ($rows as &$row) {
        $id = (int)$row['id'];
        $row['mediaType'] = ($types[$id] ?? 'VIDEO') === 'PHOTO' ? 'PHOTO' : 'VIDEO';
        $row['photos']    = $urls[$id] ?? [];
    }
    unset($row);
    return $rows;
}
