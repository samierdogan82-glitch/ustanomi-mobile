<?php

declare(strict_types=1);

// Run: php tests/php/health_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/health.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$tmp = sys_get_temp_dir() . '/health-test-' . bin2hex(random_bytes(4));
$sha = str_repeat('ab12', 10);
$mk = static function (string $name, array $files) use ($tmp): string {
    $root = "$tmp/$name";
    foreach ($files as $path => $content) {
        @mkdir(dirname("$root/$path"), 0777, true);
        file_put_contents("$root/$path", $content);
    }
    @mkdir($root, 0777, true);
    return $root;
};

// --- Commit ---
check('branch ref file', health_git_commit($mk('a', ['.git/HEAD' => "ref: refs/heads/master\n", '.git/refs/heads/master' => "$sha\n"])) === 'ab12ab1');
check('packed ref', health_git_commit($mk('b', ['.git/HEAD' => "ref: refs/heads/master\n", '.git/packed-refs' => "# pack-refs\n" . str_repeat('0', 40) . " refs/heads/other\n$sha refs/heads/master\n"])) === 'ab12ab1');
check('detached head', health_git_commit($mk('c', ['.git/HEAD' => "$sha\n"])) === 'ab12ab1');
check('no git dir -> null', health_git_commit($mk('d', [])) === null);
check('garbage head -> null', health_git_commit($mk('e', ['.git/HEAD' => "ref: ../../etc/passwd\n"])) === null);
check('unknown ref -> null', health_git_commit($mk('f', ['.git/HEAD' => "ref: refs/heads/gone\n"])) === null);
$wt = $mk('w', ['main/.git/refs/heads/feat' => "$sha\n", 'main/.git/worktrees/x/HEAD' => "ref: refs/heads/feat\n", 'main/.git/worktrees/x/commondir' => "../..\n"]);
file_put_contents("$wt/.git", "gitdir: $wt/main/.git/worktrees/x\n");
check('git worktree (.git file + commondir)', health_git_commit($wt) === 'ab12ab1');

// --- Schema state ---
$files = ['2026_01_a.sql', '2026_02_b.sql', '2026_03_c.sql'];
check('all applied', health_schema_state($files, $files) === ['latest' => '2026_03_c.sql', 'pending' => []]);
check('one pending', health_schema_state($files, ['2026_01_a.sql', '2026_02_b.sql']) === ['latest' => '2026_02_b.sql', 'pending' => ['2026_03_c.sql']]);
check('nothing applied', health_schema_state($files, []) === ['latest' => null, 'pending' => $files]);
check('extra applied rows ignored', health_schema_state($files, array_merge($files, ['old_removed.sql']))['pending'] === []);
$dir = $mk('m', ['x/2026_02_b.sql' => '', 'x/2026_01_a.sql' => '', 'x/readme.md' => '']) . '/x';
check('migration files sorted, sql only', health_migration_files($dir) === ['2026_01_a.sql', '2026_02_b.sql']);

// --- Status ---
check('ok', health_status(true, []) === 'ok');
check('pending', health_status(true, ['x.sql']) === 'migrations_pending');
check('db down wins', health_status(false, []) === 'db_down');

// --- The real checkout ---
check('real repo: every shipped migration is a .sql file name', health_migration_files(__DIR__ . '/../../database/migrations') !== []);

// --- Media prerequisites (M-3) ---
check('all media tools ready', health_media_capabilities([
    'gd' => true, 'jpeg' => true, 'png' => true, 'webp' => true,
    'exif' => true, 'exec' => true, 'ffmpeg' => true, 'ffprobe' => true,
]) === ['imagesReady' => true, 'videoReady' => true, 'exifReady' => true]);
check('missing webp marks imagesReady false', health_media_capabilities([
    'gd' => true, 'jpeg' => true, 'png' => true, 'webp' => false,
    'exif' => true, 'exec' => true, 'ffmpeg' => true, 'ffprobe' => true,
])['imagesReady'] === false);
check('missing ffmpeg marks videoReady false', health_media_capabilities([
    'gd' => true, 'jpeg' => true, 'png' => true, 'webp' => true,
    'exif' => false, 'exec' => true, 'ffmpeg' => false, 'ffprobe' => true,
]) === ['imagesReady' => true, 'videoReady' => false, 'exifReady' => false]);

// R-7: health media probe must never spawn a shell process.
$healthLib = (string)file_get_contents(__DIR__ . '/../../includes/health.php');
$healthApi = (string)file_get_contents(__DIR__ . '/../../api/health.php');
check('R-7 health endpoint never shells out',
    preg_match('/\b(?:exec|shell_exec|proc_open|passthru|system|ffmpeg_binary|ffprobe_binary)\s*\(/', $healthLib . "\n" . $healthApi) !== 1);
$binDir = "$tmp/bin";
@mkdir($binDir, 0777, true);
$fakeBin = $binDir . (DIRECTORY_SEPARATOR === '\\' ? '/fake_tool.exe' : '/fake_tool');
file_put_contents($fakeBin, 'bin');
if (DIRECTORY_SEPARATOR !== '\\') {
    @chmod($fakeBin, 0755);
}
check('R-7 health_find_binary resolves PATH without shell',
    health_find_binary('USTANOMI_NONEXISTENT_TEST_BIN', 'fake_tool', $binDir) === true
    && health_find_binary('USTANOMI_NONEXISTENT_TEST_BIN', 'missing_tool', $binDir) === false);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
