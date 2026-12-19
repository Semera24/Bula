# BULA-102 spike helpers (Git Bash). Usage: SERIAL=emulator-5554 source common.sh
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
APP="$ROOT/tools/spikes/hub_lan/app"
OUT="${OUT_DIR:-$ROOT/docs/spikes/bula-102}"
PKG=et.bula.spike.hub_lan_spike
SECRET="$(cat "$APP/assets/certs/secret.txt")"
PIN="$(cat "$APP/assets/certs/pin.txt")"
A="adb -s ${SERIAL:?set SERIAL}"
mkdir -p "$OUT"
summary() { python "$ROOT/tools/spikes/hub_lan/scripts/summary.py" "$@"; }
# Runs the in-device (loopback) 500-command test and saves the JSON line.
loopback() {
  $A logcat -c
  $A shell am start -f 0x10008000 -n $PKG/.MainActivity --es autorun "${2:-local}" >/dev/null
  local L=""
  for i in $(seq 1 100); do sleep 3; L=$($A logcat -d -s flutter:* | grep -E "load_result|load_error"); [ -n "$L" ] && break; done
  echo "$L" | sed 's/.*BULASPIKE //' | tail -1 > "$1"
  summary "$1"
}
# Runs the PC load client against https://127.0.0.1:18443 (adb forward).
desktop() {
  $A forward tcp:18443 tcp:8443 >/dev/null
  (cd "$ROOT/packages/hub_core" && dart run bin/load.dart --url https://127.0.0.1:18443 --secret "$SECRET" --pin "$PIN" --orders "${2:-250}") > "$1" 2>&1
  summary "$1"
}
stats() {
  $A forward tcp:18443 tcp:8443 >/dev/null
  curl -sk --pinnedpubkey "sha256//$(openssl x509 -in "$APP/assets/certs/hub_cert.pem" -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64)" \
    -H "Authorization: Bearer $(python -c "import hashlib,sys;print(hashlib.sha256(f'{sys.argv[1]}|dev-desktop'.encode()).hexdigest())" "$SECRET")" https://127.0.0.1:18443/v1/stats
}
