#!/usr/bin/env bash
set -Eeuo pipefail
if [[ $# != 2 ]]; then
  echo 'usage: verify-apk.sh V3_RELEASE_APK ABI[,ABI...]' >&2
  exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd)
apk=$1 expected_abis=$2
: "${APKSIGNER:=apksigner}"
command -v "$APKSIGNER" >/dev/null
[[ -f "$apk" && -r "$apk" ]]
unzip -tq "$apk"
"$APKSIGNER" verify --verbose --print-certs "$apk"
python3 "$here/inspect-apk.py" "$apk" \
  --expect-id com.volkoweb.qdone.preview.v3 --expect-name 0.6.0-preview.10 --expect-code 2066 \
  --expect-abis "$expected_abis" --require-aot
sha256sum "$apk"
