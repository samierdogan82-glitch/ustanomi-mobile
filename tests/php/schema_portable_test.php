<?php
declare(strict_types=1);

// Run: php tests/php/schema_portable_test.php   (exit code 1 on failure)
//
// database/schema.sql is applied by scripts/migrate.php on the database named
// by DB_NAME (the connection already selected it). The file must therefore not
// create or switch databases itself: a hardcoded name would make migrate.php
// write into the wrong database whenever DB_NAME differs (e.g. usta_db).

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$sql = file_get_contents(__DIR__ . '/../../database/schema.sql');
check('schema.sql is readable', $sql !== false && $sql !== '');
$sql = (string)$sql;

// Ignore comment lines so documentation can still mention names.
$code = (string)preg_replace('/^\s*--.*$/m', '', $sql);

check('no CREATE DATABASE statement', preg_match('/\bCREATE\s+(DATABASE|SCHEMA)\b/i', $code) !== 1);
check('no USE <db> statement', preg_match('/^\s*USE\s+/im', $code) !== 1);
check('no hardcoded ustanomi_db name', stripos($code, 'ustanomi_db') === false);
check('still defines the users table', preg_match('/CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+users\b/i', $code) === 1);

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
