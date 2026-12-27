#!/usr/bin/env bash
# Builds only the isolated Preview V3 package using the developer's local QA signing config.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v flutter >/dev/null || { echo "Install the project's Flutter SDK first." >&2; exit 1; }
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
if [[ ! -f "$sdk/platforms/android-36/android.jar" || ! -f "$sdk/ndk/28.2.13676358/source.properties" ]]; then
  echo "Set ANDROID_SDK_ROOT to Android SDK with platform 36 and NDK 28.2.13676358." >&2
  exit 1
fi
export ANDROID_HOME="$sdk" ANDROID_SDK_ROOT="$sdk"
export ORG_GRADLE_PROJECT_qdonePreviewV3=true
export ORG_GRADLE_PROJECT_qdoneKeeperLite=true
unset ORG_GRADLE_PROJECT_qdonePreview || true
flutter pub get --enforce-lockfile
flutter analyze
flutter test
out="${1:-$PWD/dist/qdone-0.6-preview.13}"
mkdir -p "$out"
abis='android-arm,android-arm64,android-x64'
opts=(--release --build-name=0.6.0-preview.13 --build-number=2069 "--target-platform=$abis")
flutter build apk "${opts[@]}"
cp build/app/outputs/flutter-apk/app-release.apk "$out/QDone-0.6-Preview.13-universal.apk"
flutter build apk --split-per-abi "${opts[@]}"
for abi in armeabi-v7a arm64-v8a x86_64; do
  cp "build/app/outputs/flutter-apk/app-$abi-release.apk" "$out/QDone-0.6-Preview.13-$abi.apk"
done
if [[ -z "${APKSIGNER:-}" ]]; then
  APKSIGNER="$(find "$sdk/build-tools" -type f -name apksigner -print | sort -V | tail -n 1)"
  export APKSIGNER
fi
docs/android-qa/verify-apk.sh "$out/QDone-0.6-Preview.13-universal.apk" armeabi-v7a,arm64-v8a,x86_64
for abi in armeabi-v7a arm64-v8a x86_64; do
  docs/android-qa/verify-apk.sh "$out/QDone-0.6-Preview.13-$abi.apk" "$abi"
done
(
  cd "$out"
  sha256sum QDone-0.6-Preview.13-*.apk > SHA256SUMS.txt
)
printf 'APK output: %s\n' "$out"
