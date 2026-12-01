#!/usr/bin/env bash
# Daily backup of Ustanomi: database dump + uploads/, run ON THE SERVER
# (cron, as root or the site user):
#   bash scripts/backup.sh
#
# Writes $BACKUP_DIR/ustanomi-YYYYmmdd-HHMMSS/ with
#   db.sql.gz       mysqldump --single-transaction (no table locks, consistent)
#   uploads.tar.gz  user uploads (videos, posters, documents, stories)
#   manifest.txt    tables and row counts at dump time (restore.sh compares)
#   SHA256SUMS      checksums of the files above
# The folder is written as *.partial and renamed only when complete, so a
# crash never leaves something that looks like a good backup. Backups older
# than KEEP_DAYS are removed. The DB password never appears on a command
# line (temporary 0600 option file).
#
# NOT included: the env file. It holds USTANOMI_PAYOUT_KEY, without which
# the encrypted IBANs in the dump cannot be read; keep a copy of it apart
# from these backups (password manager), never next to them.
set -euo pipefail
umask 077

SITE="${SITE:-ustanomi.com}"
SITE_HOME="${SITE_HOME:-/home/$SITE}"
WEBROOT="${WEBROOT:-$SITE_HOME/public_html}"
ENV_FILE="${ENV_FILE:-$SITE_HOME/ustanomi.env}"
BACKUP_DIR="${BACKUP_DIR:-$SITE_HOME/backups}"
KEEP_DAYS="${KEEP_DAYS:-14}"
MYSQLDUMP="${MYSQLDUMP:-mysqldump}"
MYSQL="${MYSQL:-mysql}"

die() { echo "!! $*" >&2; exit 1; }

[ -f "$ENV_FILE" ] || die "$ENV_FILE missing"
case "$BACKUP_DIR" in "$WEBROOT"|"$WEBROOT"/*) die "BACKUP_DIR must be outside the web root ($WEBROOT)";; esac
[[ "$KEEP_DAYS" =~ ^[0-9]+$ ]] && [ "$KEEP_DAYS" -ge 1 ] || die "KEEP_DAYS must be a positive number"

# KEY=VALUE like includes/pdo-security-bootstrap.php load_env_file(): no
# shell sourcing, so values are never executed. Surrounding quotes dropped.
env_get() {
  local line value
  line="$(grep -E "^[[:space:]]*$1[[:space:]]*=" "$ENV_FILE" | tail -n 1 || true)"
  value="${line#*=}"
  value="$(printf '%s' "$value" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/")"
  printf '%s' "$value"
}
DB_HOST="$(env_get DB_HOST)"; DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="$(env_get DB_PORT)"; DB_PORT="${DB_PORT:-3306}"
DB_NAME="$(env_get DB_NAME)"
DB_USER="$(env_get DB_USER)"
DB_PASS="$(env_get DB_PASS)"
[ -n "$DB_NAME" ] && [ -n "$DB_USER" ] || die "DB_NAME / DB_USER not set in $ENV_FILE"

mkdir -p "$BACKUP_DIR"
if command -v flock >/dev/null 2>&1; then
  exec 9>"$BACKUP_DIR/.lock"
  flock -n 9 || die "another backup is running"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$BACKUP_DIR/ustanomi-$STAMP"
WORK="$OUT.partial"
CNF="$(mktemp)"
cleanup() { rm -f "$CNF"; rm -rf "$WORK"; }
trap cleanup EXIT
PASS_ESC="${DB_PASS//\\/\\\\}"; PASS_ESC="${PASS_ESC//\"/\\\"}"
printf '[client]\nhost=%s\nport=%s\nuser=%s\npassword="%s"\n' "$DB_HOST" "$DB_PORT" "$DB_USER" "$PASS_ESC" > "$CNF"
mkdir "$WORK"

echo "== backup $DB_NAME -> $OUT"
# --hex-blob: VARBINARY (encrypted IBANs, TOTP secrets) survive byte-exact.
# --no-tablespaces: no PROCESS privilege needed (MySQL 8 / MariaDB).
"$MYSQLDUMP" --defaults-extra-file="$CNF" --single-transaction --quick \
  --routines --triggers --hex-blob --no-tablespaces \
  --default-character-set=utf8mb4 "$DB_NAME" | gzip -6 > "$WORK/db.sql.gz"
gzip -t "$WORK/db.sql.gz" || die "db.sql.gz is corrupt"
gzip -dc "$WORK/db.sql.gz" | tail -n 1 | grep -q "Dump completed" || die "dump did not complete"

# Exact row counts (information_schema estimates are not exact on InnoDB).
{
  echo "database=$DB_NAME"
  echo "created=$STAMP"
  "$MYSQL" --defaults-extra-file="$CNF" -N -B -e \
    "SELECT table_name FROM information_schema.tables WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE' ORDER BY table_name" "$DB_NAME" |
  while IFS= read -r t; do
    t="${t%$'\r'}"
    n="$("$MYSQL" --defaults-extra-file="$CNF" -N -B -e "SELECT COUNT(*) FROM \`$t\`" "$DB_NAME")"
    n="${n%$'\r'}"
    [[ "$n" =~ ^[0-9]+$ ]] || die "could not count rows of $t"
    printf 'rows %s %s\n' "$t" "$n"
  done
} > "$WORK/manifest.txt"
grep -q '^rows ' "$WORK/manifest.txt" || die "no tables found in $DB_NAME"

if [ -d "$WEBROOT/uploads" ]; then
  tar -C "$WEBROOT" -czf "$WORK/uploads.tar.gz" uploads
else
  tar -czf "$WORK/uploads.tar.gz" -T /dev/null
  echo "   (no $WEBROOT/uploads, empty archive)"
fi

( cd "$WORK" && sha256sum db.sql.gz uploads.tar.gz manifest.txt > SHA256SUMS )
mv "$WORK" "$OUT"
echo "   ok: $(du -sh "$OUT" | cut -f1), $(grep -c '^rows ' "$OUT/manifest.txt") tables"

# Retention: only our own folders, only older than KEEP_DAYS.
find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d -name 'ustanomi-*' ! -name '*.partial' -mtime +"$KEEP_DAYS" -print -exec rm -rf {} + |
  sed 's/^/   removed old: /'
