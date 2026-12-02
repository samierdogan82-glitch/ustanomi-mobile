<?php

declare(strict_types=1);

/**
 * Deploy health facts for api/health.php: which commit is running and
 * whether every migration in database/migrations/ was applied. Pure
 * functions, tested without a DB in tests/php/health_test.php.
 */

/** Short commit of the checkout at $root (reads .git, runs nothing); null when unknown. */
function health_git_commit(string $root): ?string
{
    // A normal clone has a .git directory; a `git worktree` has a .git file
    // pointing at its own dir, with the shared refs in that dir's commondir.
    $git = $root . '/.git';
    $common = $git;
    if (is_file($git) && preg_match('/^gitdir: (.+)$/m', (string)@file_get_contents($git), $m) === 1) {
        $git = trim($m[1]);
        $rel = trim((string)@file_get_contents($git . '/commondir'));
        $absolute = $rel !== '' && ($rel[0] === '/' || preg_match('/^[A-Za-z]:/', $rel) === 1);
        $common = $rel === '' ? $git : ($absolute ? $rel : $git . '/' . $rel);
    }
    $head = @file_get_contents($git . '/HEAD');
    if (!is_string($head)) {
        return null;
    }
    $head = trim($head);
    $sha = $head;
    if (str_starts_with($head, 'ref: ')) {
        $ref = substr($head, 5);
        if (preg_match('#^refs/[A-Za-z0-9._/\-]+$#', $ref) !== 1 || str_contains($ref, '..')) {
            return null;
        }
        $sha = trim((string)@file_get_contents($git . '/' . $ref));
        if ($sha === '' && $common !== $git) {
            $sha = trim((string)@file_get_contents($common . '/' . $ref));
        }
        if ($sha === '') {
            // Packed refs: "<sha> <ref>" lines.
            foreach (explode("\n", (string)@file_get_contents($common . '/packed-refs')) as $line) {
                if (str_ends_with(trim($line), ' ' . $ref)) {
                    $sha = substr(trim($line), 0, 40);
                    break;
                }
            }
        }
    }
    return preg_match('/^[0-9a-f]{40}$/', $sha) === 1 ? substr($sha, 0, 7) : null;
}

/** Migration file names (sorted) in $dir. */
function health_migration_files(string $dir): array
{
    $files = array_map('basename', glob($dir . '/*.sql') ?: []);
    sort($files);
    return $files;
}

/**
 * @param list<string> $files   migration files shipped with the code
 * @param list<string> $applied schema_migrations.filename rows
 * @return array{latest: ?string, pending: list<string>}
 */
function health_schema_state(array $files, array $applied): array
{
    $pending = array_values(array_diff($files, $applied));
    $done = array_values(array_intersect($files, $applied));
    return ['latest' => $done === [] ? null : end($done), 'pending' => $pending];
}

/** ok only when the database answers and no shipped migration is missing. */
function health_status(bool $dbOk, array $pending): string
{
    if (!$dbOk) {
        return 'db_down';
    }
    return $pending === [] ? 'ok' : 'migrations_pending';
}
