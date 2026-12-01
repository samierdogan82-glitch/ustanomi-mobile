#!/usr/bin/env bash
# Restore drill / disaster recovery for a scripts/backup.sh backup.
#   bash scripts/restore.sh <backup-folder> <target-db> [uploads-target-dir]
#
# Loads the dump into <target-db>, which must NOT be the live DB_NAME from
# the env file and must be empty (created when missing), then compares
# every table's row count with the backup's manifest.txt. Optionally
# unpacks uploads into an empty/new directory (never over the live web root).
# Exit 0 only when checksums, tables and row counts all match.
#
# Credentials: the env file's DB_* by default. The app user usually cannot
# CREATE DATABASE; then pass an admin option file: RESTORE_CNF=/root/.my.cnf
#
# Going live from a restored copy is a manual, approved step: point DB_NAME
# in the env file at the restored database (keep the old one until checked).
set -euo pipefail
umask 077

SITE="${SITE:-ustanomi.com}"
SITE_HOME="${SITE_HOME:-/home/$SITE}"
WEBROOT="${WEBROOT:-$SITE_HOME/public_html}"
ENV_FILE="${ENV_FILE:-$SITE_HOME/ustanomi.env}"
MYSQL="${MYSQL:-mysql}"

die() { echo "!! $*" >&2; exit 1; }
[ $# -ge 2 ] || die "usage: restore.sh <backup-folder> <target-db> [uploads-target-dir]"
SRC="${1%/}"
TARGET="$2"
UPLOADS_TO="${3:-}"

[ -d "$SRC" ] || die "$SRC is not a folder"
case "$SRC" in *.partial) die "$SRC is an incomplete backup";; esac
for f in db.sql.gz uploads.tar.gz manifest.txt SHA256SUMS; do
  [ -f "$SRC/$f" ] || die "$SRC/$f missing"
done
[[ "$TARGET" =~ ^[A-Za-z0-9_]{1,64}$ ]] || die "target db name must be [A-Za-z0-9_]"
[ -f "$ENV_FILE" ] || die "$ENV_FILE missing"

env_get() {
  local line value
  line="$(grep -E "^[[:space:]]*$1[[:space:]]*=" "$ENV_FILE" | tail -n 1 || true)"
  value="${line#*=}"
  value="$(printf '%s' "$value" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/")"
  printf '%s' "$value"
}
LIVE_DB="$(env_get DB_NAME)"
[ "$TARGET" != "$LIVE_DB" ] || die "refusing to restore over the live database ($LIVE_DB)"

CNF="$(mktemp)"
trap 'rm -f "$CNF"' EXIT
if [ -n "${RESTORE_CNF:-}" ]; then
  [ -f "$RESTORE_CNF" ] || die "RESTORE_CNF $RESTORE_CNF missing"
  cp "$RESTORE_CNF" "$CNF"
else
  DB_HOST="$(env_get DB_HOST)"; DB_PORT="$(env_get DB_PORT)"; DB_PASS="$(env_get DB_PASS)"
  PASS_ESC="${DB_PASS//\\/\\\\}"; PASS_ESC="${PASS_ESC//\"/\\\"}"
  printf '[client]\nhost=%s\nport=%s\nuser=%s\npassword="%s"\n' \
    "${DB_HOST:-127.0.0.1}" "${DB_PORT:-3306}" "$(env_get DB_USER)" "$PASS_ESC" > "$CNF"
fi
q() { "$MYSQL" --defaults-extra-file="$CNF" -N -B "$@" | tr -d '\r'; }

echo "== restore $SRC -> $TARGET"
( cd "$SRC" && sha256sum -c --quiet SHA256SUMS ) || die "checksum mismatch: backup is damaged"
echo "   checksums ok"

q -e "CREATE DATABASE IF NOT EXISTS \`$TARGET\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
existing="$(q -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '$TARGET'")"
[ "$existing" = "0" ] || die "$TARGET is not empty ($existing tables); use a new name"

gzip -dc "$SRC/db.sql.gz" | "$MYSQL" --defaults-extra-file="$CNF" --default-character-set=utf8mb4 "$TARGET"
echo "   dump loaded"

# Compare with the manifest: same tables, same exact row counts.
fail=0
expected="$(grep -c '^rows ' "$SRC/manifest.txt")"
actual="$(q -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '$TARGET' AND table_type = 'BASE TABLE'")"
if [ "$expected" != "$actual" ]; then
  echo "   tables: backup $expected, restored $actual"; fail=1
fi
while read -r _ t n; do
  got="$(q -e "SELECT COUNT(*) FROM \`$t\`" "$TARGET" 2>/dev/null || echo missing)"
  if [ "$got" != "$n" ]; then
    echo "   $t: backup $n rows, restored $got"; fail=1
  fi
done < <(grep '^rows ' "$SRC/manifest.txt")
[ "$fail" = 0 ] || die "restored copy does not match the backup"
echo "   $actual tables, row counts match"

if [ -n "$UPLOADS_TO" ]; then
  case "$(cd "$(dirname "$UPLOADS_TO")" 2>/dev/null && pwd)/$(basename "$UPLOADS_TO")" in
    "$WEBROOT"|"$WEBROOT"/*) die "refusing to unpack uploads into the live web root";;
  esac
  if [ -e "$UPLOADS_TO" ] && [ -n "$(ls -A "$UPLOADS_TO")" ]; then
    die "$UPLOADS_TO is not empty"
  fi
  mkdir -p "$UPLOADS_TO"
  tar -C "$UPLOADS_TO" -xzf "$SRC/uploads.tar.gz"
  echo "   uploads -> $UPLOADS_TO ($(find "$UPLOADS_TO" -type f | wc -l) files)"
fi
echo "== restore ok"
