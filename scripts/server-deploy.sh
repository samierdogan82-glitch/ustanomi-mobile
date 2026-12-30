#!/usr/bin/env bash
# Deploy / update Ustanomi on a CyberPanel (OpenLiteSpeed) host. Run ON THE
# SERVER over SSH as root (or the site user):
#   bash scripts/server-deploy.sh [branch]            (from inside the clone)
#   curl -fsSL <raw url>/scripts/server-deploy.sh | SITE=ustanomi.com bash -s master
#
# Layout CyberPanel creates: /home/<site>/public_html owned by the site's
# system user; the credentials file lives at /home/<site>/ustanomi.env.
set -euo pipefail

SITE="${SITE:-ustanomi.com}"
BRANCH="${1:-master}"
REPO_URL="${REPO_URL:-https://github.com/samierdogan82-glitch/ustanomi-mobile.git}"
SITE_HOME="${SITE_HOME:-/home/$SITE}"
WEBROOT="${WEBROOT:-$SITE_HOME/public_html}"
ENV_FILE="${ENV_FILE:-$SITE_HOME/ustanomi.env}"

# lsphp first (CyberPanel), then whatever php is on PATH.
if [ -z "${PHP_BIN:-}" ]; then
  for c in /usr/local/lsws/lsphp82/bin/php /usr/local/lsws/lsphp83/bin/php /usr/local/lsws/lsphp81/bin/php "$(command -v php || true)"; do
    if [ -n "$c" ] && [ -x "$c" ]; then PHP_BIN="$c"; break; fi
  done
fi
[ -n "${PHP_BIN:-}" ] || { echo "!! php not found (expected /usr/local/lsws/lsphp82/bin/php)" >&2; exit 1; }

echo "== Ustanomi deploy: $BRANCH -> $WEBROOT (php: $PHP_BIN)"
[ -d "$SITE_HOME" ] || { echo "!! $SITE_HOME missing: create the website for $SITE in CyberPanel first." >&2; exit 1; }
mkdir -p "$WEBROOT"

if [ ! -d "$WEBROOT/.git" ]; then
  # A fresh CyberPanel site only holds an index.html placeholder and .well-known.
  find "$WEBROOT" -mindepth 1 -maxdepth 1 ! -name '.well-known' ! -name 'index.html' | grep -q . && {
    echo "!! $WEBROOT is not empty and not a git clone. Move its contents away first." >&2; exit 1; }
  rm -f "$WEBROOT/index.html"
  git clone --branch "$BRANCH" "$REPO_URL" "$WEBROOT.tmp"
  cp -a "$WEBROOT.tmp/." "$WEBROOT/"
  rm -rf "$WEBROOT.tmp"
fi

cd "$WEBROOT"
git config --global --add safe.directory "$WEBROOT" 2>/dev/null || true
git fetch --prune origin
git checkout -q "$BRANCH"
git pull --ff-only origin "$BRANCH"

mkdir -p uploads/documents uploads/videos uploads/stories uploads/posters

if [ ! -f "$ENV_FILE" ]; then
  echo "!! $ENV_FILE is missing. Create it (see docs/DEPLOY_CYBERPANEL.md) and rerun." >&2
  exit 1
fi

# Files must belong to the site's system user: lsphp runs as that user and
# must be able to write uploads/, and must NOT be able to write the code.
SITE_USER="$(stat -c %U "$SITE_HOME")"
SITE_GROUP="$(stat -c %G "$SITE_HOME")"
if [ "$(id -u)" = "0" ]; then
  chown -R "$SITE_USER:$SITE_GROUP" "$WEBROOT" "$ENV_FILE"
fi
chmod 600 "$ENV_FILE"
find "$WEBROOT" -type d -exec chmod 755 {} +
find "$WEBROOT" -type f -exec chmod 644 {} +
chmod -R 750 "$WEBROOT/uploads"
chmod 700 "$WEBROOT/.git"

run_as_site() { if [ "$(id -u)" = "0" ]; then su -s /bin/bash "$SITE_USER" -c "$1"; else bash -c "$1"; fi; }

echo "== PHP: $("$PHP_BIN" -v | head -1)"
run_as_site "cd '$WEBROOT' && '$PHP_BIN' -l includes/pdo-security-bootstrap.php >/dev/null"
run_as_site "cd '$WEBROOT' && USTANOMI_ENV_FILE='$ENV_FILE' '$PHP_BIN' scripts/migrate.php"

echo "== Smoke test"
run_as_site "cd '$WEBROOT' && USTANOMI_ENV_FILE='$ENV_FILE' '$PHP_BIN' -r 'require \"includes/pdo-security-bootstrap.php\"; echo \"DB ok, users: \" . db()->query(\"SELECT COUNT(*) FROM users\")->fetchColumn() . PHP_EOL;'"
echo "== Deploy finished: $(git rev-parse --short HEAD)"
