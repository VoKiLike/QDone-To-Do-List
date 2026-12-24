#!/usr/bin/env bash
set -Eeuo pipefail
if [[ $# != 2 ]]; then
  echo 'usage: verify-apk.sh V3_RELEASE_APK ABI[,ABI...]' >&2
  exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd)
apk=$1 expected_abis=$2
# Flutter 3.38.4 multiplies the selected ABI ID by 1000 for --split-per-abi.
# Universal uses the base app version code. Reject unrecognized ABI sets.
case "$expected_abis" in
  armeabi-v7a,arm64-v8a,x86_64) expected_code=2068 ;;
  armeabi-v7a) expected_code=3068 ;;
  arm64-v8a) expected_code=4068 ;;
  x86_64) expected_code=6068 ;;
  *) echo "Unexpected ABI set: $expected_abis" >&2; exit 2 ;;
esac
: "${APKSIGNER:=apksigner}"
command -v "$APKSIGNER" >/dev/null
[[ -f "$apk" && -r "$apk" ]]
unzip -tq "$apk"
"$APKSIGNER" verify --verbose --print-certs "$apk"
python3 "$here/inspect-apk.py" "$apk" \
  --expect-id com.volkoweb.qdone.preview.v3 --expect-name 0.6.0-preview.12 --expect-code "$expected_code" \
  --expect-abis "$expected_abis" --require-aot --require-offline
sha256sum "$apk"
