#!/usr/bin/env bash
# Exercise the real CI guard without signing, networking or building artifacts.
set -euo pipefail
cd "$(dirname "$0")/.."
stub=$(mktemp -d)
trap 'rm -f "$stub/flutter"; rmdir "$stub"' EXIT
printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\n" "$@"' > "$stub/flutter"
chmod +x "$stub/flutter"
export PATH="$stub:$PATH"
export USTANOMI_FCM_API_KEY=fixture-key USTANOMI_FCM_PROJECT_ID=fixture-id
export USTANOMI_FCM_SENDER_ID=123 USTANOMI_FCM_ANDROID_APP_ID=1:123:android:abc
export USTANOMI_FCM_IOS_APP_ID=1:123:ios:abc
unset USTANOMI_ALLOW_DEBUG_APK
for base in '' 'http://ustanomi.com' 'https://test.ustanomi.com' 'https://localhost' 'https://ustanomi.com.evil.invalid' 'https://ustanomi.com@test.ustanomi.com'; do
  if USTANOMI_API_BASE="$base" bash tool/build_release.sh appbundle >/dev/null 2>&1; then
    echo "Unexpected signed target $base" >&2
    exit 1
  fi
done
echo 'PASS rejected six invalid API targets'
export USTANOMI_API_BASE=https://ustanomi.com
if USTANOMI_FCM_API_KEY='' bash tool/build_release.sh appbundle >/dev/null 2>&1; then
  exit 1
fi
echo 'PASS rejected missing FCM configuration'
for target in apk appbundle ios; do
  result=$(bash tool/build_release.sh "$target")
  platform=ANDROID
  if [[ "$target" == ios ]]; then
    platform=IOS
    grep -Fxq -- '--no-codesign' <<< "$result"
  fi
  for name in API_BASE FCM_PROJECT_ID FCM_SENDER_ID FCM_API_KEY "FCM_${platform}_APP_ID"; do
    key="USTANOMI_$name"
    grep -Fxq -- "--dart-define=$key=${!key}" <<< "$result"
  done
  grep -Fxq -- "--dart-define=APP_BUILD=$(awk '/^version:/{print $2}' pubspec.yaml | tr -d '\r')" <<< "$result"
  echo "PASS $target API, FCM and version"
done
