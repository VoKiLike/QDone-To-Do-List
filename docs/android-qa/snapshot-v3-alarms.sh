#!/usr/bin/env bash
# Read-only diagnostic: use exclusively with the dedicated side-by-side V3 preview.
# Specify an attached test device with ANDROID_SERIAL when more than one exists.
set -Eeuo pipefail
pkg=com.volkoweb.qdone.preview.v3
if [[ $# != 1 || ! "$1" =~ ^[a-zA-Z0-9._-]+$ ]]; then
  echo 'usage: snapshot-v3-alarms.sh STAGE (e.g. background-before-due)' >&2
  exit 2
fi
command -v adb >/dev/null
[[ $(adb get-state) == device ]] || exit 1
adb shell pm path "$pkg" | grep -q '^package:' || { echo 'Preview V3 not installed on this device' >&2; exit 1; }
echo "stage: $1"
adb shell 'date +%Y-%m-%dT%H:%M:%S%z; getprop ro.product.manufacturer; getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.version.sdk'
printf 'expected package: %s\n' "$pkg"
pid=$(adb shell pidof "$pkg" || true)
printf 'process PID (none does not mean force-stopped): %s\n' "${pid:-none}"
printf '\npermissions and stopped-state flags\n'
adb shell dumpsys package "$pkg" | grep -E 'POST_NOTIFICATIONS|SCHEDULE_EXACT_ALARM|versionCode=|versionName=|stopped=|targetSdk=' || true
printf '\nAppOps\n'
for op in POST_NOTIFICATION SCHEDULE_EXACT_ALARM; do
  adb shell cmd appops get "$pkg" "$op" 2>/dev/null || true
done
printf '\nregistered alarms (matching this package)\n'
adb shell dumpsys alarm | grep -F "$pkg" || true
printf '\nnotification service (matching this package, system-redacted)\n'
adb shell dumpsys notification | grep -F "$pkg" || true
printf '\nactive power-idle markers\n'
adb shell dumpsys deviceidle | grep -E '^ *m(LightState|State|ScreenOn|Charging|ForceIdle)=' || true
