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
#
# Off-site copy (optional, docs/DEPLOY_CYBERPANEL.md "Yedekleme"): when the
# env file sets BACKUP_OFFSITE=user@host:/absolute/path, the finished folder
# is copied there with rsync over SSH (as *.partial, renamed when complete)
# and remote ustanomi-* folders older than BACKUP_OFFSITE_KEEP_DAYS (30) are
# removed. BACKUP_OFFSITE_PORT (22), BACKUP_OFFSITE_KEY
# ($SITE_HOME/.ssh/backup_ed25519). The host key must already be known
# (StrictHostKeyChecking). An off-site failure keeps the local backup and
# exits non-zero so cron reports it.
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
RSYNC="${RSYNC:-rsync}"
SSH="${SSH:-ssh}"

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

# --- Off-site copy -----------------------------------------------------------
OFFSITE="$(env_get BACKUP_OFFSITE)"
[ -n "$OFFSITE" ] || { echo "   off-site: not configured (BACKUP_OFFSITE)"; exit 0; }
# user@host:/abs/path with safe characters only; never "/" or a top-level dir.
[[ "$OFFSITE" =~ ^[A-Za-z0-9._-]+@[A-Za-z0-9.-]+:(/[A-Za-z0-9._-]+){2,}$ ]] ||
  die "BACKUP_OFFSITE must look like user@host:/abs/path (2+ levels); local backup kept at $OUT"
OFF_HOST="${OFFSITE%%:*}"
OFF_PATH="${OFFSITE#*:}"
OFF_PORT="$(env_get BACKUP_OFFSITE_PORT)"; OFF_PORT="${OFF_PORT:-22}"
OFF_KEY="$(env_get BACKUP_OFFSITE_KEY)"; OFF_KEY="${OFF_KEY:-$SITE_HOME/.ssh/backup_ed25519}"
OFF_KEEP="$(env_get BACKUP_OFFSITE_KEEP_DAYS)"; OFF_KEEP="${OFF_KEEP:-30}"
[[ "$OFF_PORT" =~ ^[0-9]{1,5}$ ]] || die "BACKUP_OFFSITE_PORT must be a number"
[[ "$OFF_KEEP" =~ ^[0-9]+$ ]] && [ "$OFF_KEEP" -ge 1 ] || die "BACKUP_OFFSITE_KEEP_DAYS must be a positive number"
[ -f "$OFF_KEY" ] || die "off-site key $OFF_KEY missing; local backup kept at $OUT"
SSH_OPTS=(-p "$OFF_PORT" -i "$OFF_KEY" -o BatchMode=yes -o StrictHostKeyChecking=yes)
NAME="$(basename "$OUT")"

echo "== off-site -> $OFF_HOST:$OFF_PATH"
"$SSH" "${SSH_OPTS[@]}" "$OFF_HOST" "mkdir -p '$OFF_PATH' && rm -rf '$OFF_PATH/$NAME.partial'" ||
  die "off-site: cannot reach $OFF_HOST; local backup kept at $OUT"
"$RSYNC" -a -e "$SSH ${SSH_OPTS[*]}" "$OUT/" "$OFF_HOST:$OFF_PATH/$NAME.partial/" ||
  die "off-site: copy failed; local backup kept at $OUT"
# Rename only after a checksum check on the far side.
"$SSH" "${SSH_OPTS[@]}" "$OFF_HOST" \
  "cd '$OFF_PATH/$NAME.partial' && sha256sum -c --quiet SHA256SUMS && cd .. && mv '$NAME.partial' '$NAME' &&
   find '$OFF_PATH' -mindepth 1 -maxdepth 1 -type d -name 'ustanomi-*' ! -name '*.partial' -mtime +$OFF_KEEP -print -exec rm -rf {} +" |
  sed 's/^/   removed old (off-site): /' ||
  die "off-site: checksum or rename failed; local backup kept at $OUT"
echo "   off-site ok: $OFF_HOST:$OFF_PATH/$NAME"
