#!/usr/bin/env bash
# Runs every DB+HTTP test in this folder against a local MySQL and a local
# PHP server that are already running. Used by CI (.github/workflows/php-api.yml)
# and usable by hand:
#
#   DB_HOST=127.0.0.1 DB_PORT=3306 DB_NAME=... DB_USER=... DB_PASS=... \
#   T1_BASE_URL=http://127.0.0.1:8099 bash tests/php_db/run-all.sh
#
# The server must have been started with the same environment (flags, keys,
# review phone). A test either passes, skips itself with a line starting
# "SKIPPED", or fails; anything else is a failure. MIN_PASS guards against
# the whole suite quietly skipping.
set -u
cd "$(dirname "$0")/../.."

PHP_BIN="${PHP_BIN:-php}"
MIN_PASS="${MIN_PASS:-20}"
passed=0
skipped=0
failed=0
failed_names=""

for t in tests/php_db/*_test.php; do
    # Tests sign in and post repeatedly from one address; start each with a clean slate.
    "$PHP_BIN" -r '
        $pdo = new PDO(sprintf("mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4", getenv("DB_HOST"), getenv("DB_PORT") ?: "3306", getenv("DB_NAME")),
            getenv("DB_USER") ?: "root", getenv("DB_PASS") ?: "");
        $pdo->exec("DELETE FROM rate_limits");
    ' || { echo "could not reach the test database"; exit 2; }

    out="$("$PHP_BIN" "$t" 2>&1)"
    code=$?
    last="$(printf '%s\n' "$out" | grep -v '^$' | tail -1)"
    name="$(basename "$t")"
    if [ "$code" -eq 0 ] && [ "${last#SKIPPED}" != "$last" ]; then
        case "$name" in
            *dispute*|*payout*|*refund*|*escrow*|*money*|*checkout*|*payment*|*settlement*)
                failed=$((failed + 1))
                failed_names="$failed_names $name(SKIPPED_NOT_ALLOWED)"
                echo "FAIL  $name (money test skipped in CI: $last)"
                ;;
            *)
                skipped=$((skipped + 1))
                echo "SKIP  $name  ($last)"
                ;;
        esac
    elif [ "$code" -eq 0 ]; then
        passed=$((passed + 1))
        echo "PASS  $name"
    else
        failed=$((failed + 1))
        failed_names="$failed_names $name"
        echo "FAIL  $name (exit $code)"
        printf '%s\n' "$out" | grep -v '^PASS ' | tail -25
    fi
done

echo
echo "passed: $passed  skipped: $skipped  failed: $failed"
if [ "$failed" -gt 0 ]; then
    echo "failed:$failed_names"
    exit 1
fi
if [ "$passed" -lt "$MIN_PASS" ]; then
    echo "only $passed tests ran to a pass; expected at least $MIN_PASS (is the environment set?)"
    exit 1
fi
