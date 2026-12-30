#!/usr/bin/env bash
# Run from flutter_app. Only test APKs and unsigned iOS builds may target G3.
set -euo pipefail
target=${1:?expected apk, appbundle or ios}
case "$target" in
  apk|appbundle) app_id=${USTANOMI_FCM_ANDROID_APP_ID:-} ;;
  ios) app_id=${USTANOMI_FCM_IOS_APP_ID:-} ;;
  *) exit 2 ;;
esac

production=true
if [[ "$target" == ios || ( "$target" == apk && "${USTANOMI_ALLOW_DEBUG_APK:-}" == true && ! -f android/key.properties ) ]]; then
  production=false
fi
base=${USTANOMI_API_BASE:-}
if [[ "$production" == true ]]; then
  # Exact HTTPS origin. Reject empty, test, localhost, credentials and lookalike hosts.
  [[ "$base" == https://ustanomi.com ]] || {
    echo '::error::Invalid USTANOMI_API_BASE for a signed release' >&2
    exit 1
  }
  for value in "${USTANOMI_FCM_PROJECT_ID:-}" "${USTANOMI_FCM_SENDER_ID:-}" "${USTANOMI_FCM_API_KEY:-}" "$app_id"; do
    [[ "$value" =~ ^[a-zA-Z0-9_:.-]+$ ]] || {
      echo '::error::Missing or invalid Firebase client configuration' >&2
      exit 1
    }
  done
elif [[ -n "$base" && "$base" != https://test.ustanomi.com && "$base" != https://ustanomi.com ]]; then
  echo '::error::Invalid USTANOMI_API_BASE for CI' >&2
  exit 1
fi

version=$(awk '$1 == "version:" { sub(/\r$/, "", $2); print $2 }' pubspec.yaml)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]] || exit 1
args=(
  --release
  "--dart-define=APP_BUILD=$version"
  "--dart-define=USTANOMI_API_BASE=$base"
  "--dart-define=USTANOMI_PUBLIC_BASE_URL=$base"
  "--dart-define=USTANOMI_FCM_PROJECT_ID=${USTANOMI_FCM_PROJECT_ID:-}"
  "--dart-define=USTANOMI_FCM_SENDER_ID=${USTANOMI_FCM_SENDER_ID:-}"
  "--dart-define=USTANOMI_FCM_API_KEY=${USTANOMI_FCM_API_KEY:-}"
)
if [[ "$target" == ios ]]; then
  args+=(--no-codesign "--dart-define=USTANOMI_FCM_IOS_APP_ID=$app_id")
else
  args+=("--dart-define=USTANOMI_FCM_ANDROID_APP_ID=$app_id")
fi
exec flutter build "$target" "${args[@]}"
