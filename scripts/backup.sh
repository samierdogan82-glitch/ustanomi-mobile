#!/usr/bin/env bash
# Daily backup of Ustanomi: database dump + uploads/, run ON THE SERVER
# (cron, as root or the site user):
#   bash scripts/backup.sh
#
# Writes $BACKUP_DIR/ustanomi-YYYYmmdd-HHMMSS/ with
#   db.sql.gz.age (or db.sql.gz)           mysqldump --single-transaction
#   uploads.tar.gz.age (or uploads.tar.gz) user uploads (videos, posters, docs)
#   manifest.txt                           tables and exact row counts
#   SHA256SUMS                             checksums of archive files + manifest
# When BACKUP_AGE_RECIPIENT or BACKUP_AGE_RECIPIENT_FILE is set (recommended
# and REQUIRED whenever BACKUP_OFFSITE is configured), streams directly through
# `age` so no plaintext dump or upload tarball ever lands on disk.
#
# NOT included: ustanomi.env nor the `age` private key (identity).
# ustanomi.env holds USTANOMI_PAYOUT_KEY, USTANOMI_ID_HASH_KEY, and
# ADMIN_TOTP_KEY; without them encrypted IBANs, TCKN/VKN hashes and audit
# keys cannot be restored/verified. Keep both ustanomi.env and the `age`
# private key strictly separate/offline from backups.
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
AGE="${AGE:-age}"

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

OFFSITE="${BACKUP_OFFSITE:-$(env_get BACKUP_OFFSITE)}"
AGE_RECIPIENT="${BACKUP_AGE_RECIPIENT:-$(env_get BACKUP_AGE_RECIPIENT)}"
AGE_RECIPIENT_FILE="${BACKUP_AGE_RECIPIENT_FILE:-$(env_get BACKUP_AGE_RECIPIENT_FILE)}"
ALLOW_PLAINTEXT="${BACKUP_ALLOW_PLAINTEXT:-$(env_get BACKUP_ALLOW_PLAINTEXT)}"

AGE_ARGS=()
USE_AGE=0
if [ -n "$AGE_RECIPIENT" ]; then
  [[ "$AGE_RECIPIENT" =~ ^age1[0-9a-z]{20,}$ ]] || die "BACKUP_AGE_RECIPIENT must be a valid age1... public key"
  AGE_ARGS+=(-r "$AGE_RECIPIENT")
  USE_AGE=1
elif [ -n "$AGE_RECIPIENT_FILE" ]; then
  [ -r "$AGE_RECIPIENT_FILE" ] || die "BACKUP_AGE_RECIPIENT_FILE missing or unreadable: $AGE_RECIPIENT_FILE"
  AGE_ARGS+=(-R "$AGE_RECIPIENT_FILE")
  USE_AGE=1
fi

if [ "$USE_AGE" = 1 ]; then
  command -v "$AGE" >/dev/null 2>&1 || die "age binary ($AGE) not found; refusing unencrypted fallback"
elif [ -n "$OFFSITE" ] && [ "$ALLOW_PLAINTEXT" != "1" ]; then
  die "BACKUP_OFFSITE requires BACKUP_AGE_RECIPIENT or BACKUP_AGE_RECIPIENT_FILE (fail-closed against plaintext off-site backups)"
fi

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
if [ "$USE_AGE" = 1 ]; then
  DB_ARTIFACT="db.sql.gz.age"
  UPLOADS_ARTIFACT="uploads.tar.gz.age"
  "$MYSQLDUMP" --defaults-extra-file="$CNF" --single-transaction --quick \
    --routines --triggers --hex-blob --no-tablespaces \
    --default-character-set=utf8mb4 "$DB_NAME" | gzip -6 | "$AGE" "${AGE_ARGS[@]}" > "$WORK/$DB_ARTIFACT"
  [ -s "$WORK/$DB_ARTIFACT" ] || die "$DB_ARTIFACT is empty"
else
  DB_ARTIFACT="db.sql.gz"
  UPLOADS_ARTIFACT="uploads.tar.gz"
  "$MYSQLDUMP" --defaults-extra-file="$CNF" --single-transaction --quick \
    --routines --triggers --hex-blob --no-tablespaces \
    --default-character-set=utf8mb4 "$DB_NAME" | gzip -6 > "$WORK/$DB_ARTIFACT"
  gzip -t "$WORK/$DB_ARTIFACT" || die "$DB_ARTIFACT is corrupt"
  gzip -dc "$WORK/$DB_ARTIFACT" | tail -n 1 | grep -q "Dump completed" || die "dump did not complete"
fi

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

if [ "$USE_AGE" = 1 ]; then
  if [ -d "$WEBROOT/uploads" ]; then
    tar -C "$WEBROOT" -czf - uploads | "$AGE" "${AGE_ARGS[@]}" > "$WORK/$UPLOADS_ARTIFACT"
  else
    tar -czf - -T /dev/null | "$AGE" "${AGE_ARGS[@]}" > "$WORK/$UPLOADS_ARTIFACT"
    echo "   (no $WEBROOT/uploads, empty archive)"
  fi
  [ -s "$WORK/$UPLOADS_ARTIFACT" ] || die "$UPLOADS_ARTIFACT is empty"
else
  if [ -d "$WEBROOT/uploads" ]; then
    tar -C "$WEBROOT" -czf "$WORK/$UPLOADS_ARTIFACT" uploads
  else
    tar -czf "$WORK/$UPLOADS_ARTIFACT" -T /dev/null
    echo "   (no $WEBROOT/uploads, empty archive)"
  fi
fi

( cd "$WORK" && sha256sum "$DB_ARTIFACT" "$UPLOADS_ARTIFACT" manifest.txt > SHA256SUMS )
mv "$WORK" "$OUT"
echo "   ok: $(du -sh "$OUT" | cut -f1), $(grep -c '^rows ' "$OUT/manifest.txt") tables (age=$USE_AGE)"

# Retention: only our own folders, only older than KEEP_DAYS.
find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d -name 'ustanomi-*' ! -name '*.partial' -mtime +"$KEEP_DAYS" -print -exec rm -rf {} + |
  sed 's/^/   removed old: /'

# --- Off-site copy -----------------------------------------------------------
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
