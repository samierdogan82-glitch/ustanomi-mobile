#!/usr/bin/env bash
# Deploy / update Ustanomi on a cPanel host. Run ON THE SERVER over SSH:
#   bash ~/public_html/scripts/server-deploy.sh [branch]
# First run: clones the repo into public_html (must be empty or already a clone).
set -euo pipefail

REPO_URL="${REPO_URL:-https://github.com/samierdogan82-glitch/ustanomi-mobile.git}"
BRANCH="${1:-master}"
WEBROOT="${WEBROOT:-$HOME/public_html}"
PHP_BIN="${PHP_BIN:-$(command -v php)}"

echo "== Ustanomi deploy: $BRANCH -> $WEBROOT"

if [ ! -d "$WEBROOT/.git" ]; then
  if [ -n "$(ls -A "$WEBROOT" 2>/dev/null | grep -v -E '^(cgi-bin|\.well-known)$' || true)" ]; then
    echo "!! $WEBROOT is not empty and not a git clone. Move its contents away first." >&2
    exit 1
  fi
  git clone --branch "$BRANCH" "$REPO_URL" "$WEBROOT.tmp"
  cp -a "$WEBROOT.tmp/." "$WEBROOT/"
  rm -rf "$WEBROOT.tmp"
fi

cd "$WEBROOT"
git fetch --prune origin
git checkout -q "$BRANCH"
git pull --ff-only origin "$BRANCH"

# Writable upload folders (owner only; .htaccess blocks script execution).
mkdir -p uploads/documents uploads/videos uploads/stories
chmod 750 uploads uploads/documents uploads/videos uploads/stories

# Credentials file lives one level above the web root.
if [ ! -f "$HOME/ustanomi.env" ]; then
  echo "!! $HOME/ustanomi.env is missing. Create it (see docs/DEPLOY_CPANEL.md) and rerun." >&2
  exit 1
fi
chmod 600 "$HOME/ustanomi.env"

echo "== PHP: $($PHP_BIN -v | head -1)"
"$PHP_BIN" -l includes/pdo-security-bootstrap.php >/dev/null
"$PHP_BIN" scripts/migrate.php

echo "== Smoke test"
"$PHP_BIN" -r 'require "includes/pdo-security-bootstrap.php"; $n = db()->query("SELECT COUNT(*) FROM users")->fetchColumn(); echo "DB ok, users: $n\n";'
echo "== Deploy finished: $(git rev-parse --short HEAD)"
