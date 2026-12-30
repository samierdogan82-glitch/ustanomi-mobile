<?php
declare(strict_types=1);

// Run: php tests/php/video_trim_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/video-upload.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

function trim_error(mixed $s, mixed $e): ?string
{
    try {
        parse_trim_range($s, $e);
        return null;
    } catch (RuntimeException $ex) {
        return $ex->getMessage();
    }
}

// parse_trim_range
check('no trim fields: null', parse_trim_range(null, null) === null && parse_trim_range('', '') === null);
check('valid range', parse_trim_range('1500', '9000') === ['start' => 1500, 'end' => 9000]);
check('ints accepted', parse_trim_range(0, 60000) === ['start' => 0, 'end' => 60000]);
check('only one end: rejected', trim_error('1000', null) !== null && trim_error(null, '5000') !== null);
check('end before start: rejected', trim_error('5000', '4000') !== null);
check('negative start: rejected', trim_error('-1', '4000') !== null);
check('non-numeric: rejected', trim_error('1s', '4000') !== null);
check('under 1 s: rejected', trim_error('1000', '1999') === 'Kırpılan video en az 1 saniye olmalıdır.');
check('exactly 1 s: ok', parse_trim_range('1000', '2000') !== null);
check('over the max length: rejected', trim_error('0', (string)(USTANOMI_VIDEO_MAX_DURATION_MS + 1)) === 'Video en fazla 60 saniye olabilir.');
check('a 60 s window of a longer video: ok', parse_trim_range('30000', '90000') === ['start' => 30000, 'end' => 90000]);

// ffmpeg_trim_command: escaped paths, seconds with 3 decimals, stream copy
$cmd = ffmpeg_trim_command('/usr/bin/ffmpeg', "/up/a b'.mp4", '/up/out.mp4', 1500, 9250);
check('times in seconds', str_contains($cmd, ' -ss 1.500 -to 9.250 '));
check('no re-encode', str_contains($cmd, ' -c copy '));
check('input path escaped', str_contains($cmd, escapeshellarg("/up/a b'.mp4")));
check('output path escaped', str_ends_with($cmd, escapeshellarg('/up/out.mp4')));
check('no stdin, overwrite', str_contains($cmd, '-nostdin -y'));

// poster at a chosen time
check('poster time is passed through', str_contains(ffmpeg_poster_command('/f', '/v.mp4', '/p.jpg', 2500), ' -ss 2.500 '));

// Endpoint wiring (no DB / ffmpeg here: read the source)
$src = (string)file_get_contents(__DIR__ . '/../../api/talent_video_upload.php');
check('trim range parsed before the file is read', strpos($src, 'parse_trim_range(') < strpos($src, 'validate_uploaded_video('));
check('no ffmpeg + trim: 503 TRIM_UNAVAILABLE', str_contains($src, "'errorCode' => 'TRIM_UNAVAILABLE'") && str_contains($src, '], 503);'));
check('a different trim is not a duplicate', str_contains($src, "hash('sha256', \$video['sha256'] . '|' . \$trim['start'] . '-' . \$trim['end'])"));
check('dedupe key is stored', str_contains($src, "':sha'      => \$dedupeSha"));
check('failed trim removes the file', str_contains($src, "if (!trim_video_file(\$destPath, \$trim['start'], \$trim['end'])) {\n        @unlink(\$destPath);") || str_contains($src, "if (!trim_video_file(\$destPath, \$trim['start'], \$trim['end'])) {\r\n        @unlink(\$destPath);"));
check('size and duration follow the clip', str_contains($src, "\$video['size'] = (int)filesize(\$destPath);") && str_contains($src, "\$durationMs    = \$trim['end'] - \$trim['start'];"));
check('cover time shifts into the clip', str_contains($src, "max(0, \$coverMs - (\$trim['start'] ?? 0))"));

exit($failures === 0 ? 0 : 1);
