#!/usr/bin/env bash
# Restore drill / disaster recovery for a scripts/backup.sh backup.
#   bash scripts/restore.sh <backup-folder> <target-db> [uploads-target-dir]
#
# Supports both age-encrypted archives (db.sql.gz.age / uploads.tar.gz.age,
# requiring BACKUP_AGE_IDENTITY=/path/to/age.key) and legacy unencrypted
# archives (db.sql.gz / uploads.tar.gz). Streams decryption directly without
# leaving intermediate plaintext dumps on disk.
#
# Credentials: the env file's DB_* by default. Pass RESTORE_CNF=/root/.my.cnf
# when an elevated MySQL option file is needed to CREATE DATABASE.
set -euo pipefail
umask 077

SITE="${SITE:-ustanomi.com}"
SITE_HOME="${SITE_HOME:-/home/$SITE}"
WEBROOT="${WEBROOT:-$SITE_HOME/public_html}"
ENV_FILE="${ENV_FILE:-$SITE_HOME/ustanomi.env}"
MYSQL="${MYSQL:-mysql}"
AGE="${AGE:-age}"

die() { echo "!! $*" >&2; exit 1; }
[ $# -ge 2 ] || die "usage: restore.sh <backup-folder> <target-db> [uploads-target-dir]"
SRC="${1%/}"
TARGET="$2"
UPLOADS_TO="${3:-}"

[ -d "$SRC" ] || die "$SRC is not a folder"
case "$SRC" in *.partial) die "$SRC is an incomplete backup";; esac

USE_AGE=0
if [ -f "$SRC/db.sql.gz.age" ]; then
  USE_AGE=1
  DB_ARCHIVE="db.sql.gz.age"
  UPLOADS_ARCHIVE="uploads.tar.gz.age"
  command -v "$AGE" >/dev/null 2>&1 || die "age binary ($AGE) missing; cannot decrypt $SRC"
  [ -n "${BACKUP_AGE_IDENTITY:-}" ] && [ -r "${BACKUP_AGE_IDENTITY:-}" ] ||
    die "BACKUP_AGE_IDENTITY must point to a readable age identity file"
elif [ -f "$SRC/db.sql.gz" ]; then
  DB_ARCHIVE="db.sql.gz"
  UPLOADS_ARCHIVE="uploads.tar.gz"
else
  die "$SRC/db.sql.gz.age or db.sql.gz missing"
fi

for f in "$DB_ARCHIVE" "$UPLOADS_ARCHIVE" manifest.txt SHA256SUMS; do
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

echo "== restore $SRC -> $TARGET (age=$USE_AGE)"
( cd "$SRC" && sha256sum -c --quiet SHA256SUMS ) || die "checksum mismatch: backup is damaged"
echo "   checksums ok"

q -e "CREATE DATABASE IF NOT EXISTS \`$TARGET\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
existing="$(q -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '$TARGET'")"
[ "$existing" = "0" ] || die "$TARGET is not empty ($existing tables); use a new name"

if [ "$USE_AGE" = 1 ]; then
  "$AGE" -d -i "$BACKUP_AGE_IDENTITY" "$SRC/$DB_ARCHIVE" | gzip -dc | \
    "$MYSQL" --defaults-extra-file="$CNF" --default-character-set=utf8mb4 "$TARGET"
else
  gzip -dc "$SRC/$DB_ARCHIVE" | \
    "$MYSQL" --defaults-extra-file="$CNF" --default-character-set=utf8mb4 "$TARGET"
fi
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
  if [ "$USE_AGE" = 1 ]; then
    "$AGE" -d -i "$BACKUP_AGE_IDENTITY" "$SRC/$UPLOADS_ARCHIVE" | tar -C "$UPLOADS_TO" -xzf -
  else
    tar -C "$UPLOADS_TO" -xzf "$SRC/$UPLOADS_ARCHIVE"
  fi
  echo "   uploads -> $UPLOADS_TO ($(find "$UPLOADS_TO" -type f | wc -l) files)"
fi
echo "== restore ok"
