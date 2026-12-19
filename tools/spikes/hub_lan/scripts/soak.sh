# BULA-102b soak (Git Bash): steady orders from the PC over USB for MINUTES
# with the hub's screen off and the battery reported as unplugged, so Doze
# and Samsung battery management can act as on a real counter.
#   SERIAL=<serial> FWD=18443 MODE=optimised|unrestricted MINUTES=120 \
#   PACE_MS=5000 OUT_DIR=<dir> bash soak.sh
# MODE maps to Samsung's per-app battery setting:
#   optimised    = default (app NOT on the power-save allowlist)
#   unrestricted = app on the power-save allowlist (deviceidle whitelist +pkg)
# Restores: allowlist entry removed, battery reset, at the end.
# Records only counts, timings, battery level and power states.
SERIAL=${SERIAL:?}; source "$(dirname "$0")/common.sh"
FWD=${FWD:-18443}; MODE=${MODE:-optimised}; MINUTES=${MINUTES:-120}; PACE_MS=${PACE_MS:-5000}
ORDERS=$((MINUTES * 60 * 1000 / PACE_MS))
SPKI="sha256//$(openssl x509 -in "$APP/assets/certs/hub_cert.pem" -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64)"
J="$OUT/soak_${MODE}.txt"; S="$OUT/soak_${MODE}_samples.log"
$A forward tcp:$FWD tcp:8443 >/dev/null
if [ "$MODE" = unrestricted ]; then $A shell cmd deviceidle whitelist +$PKG >/dev/null
else $A shell cmd deviceidle whitelist -$PKG >/dev/null; fi
sample() {
  local h; h=$(curl -sk --max-time 3 --pinnedpubkey "$SPKI" https://127.0.0.1:$FWD/v1/health | python -c "import sys,json
try:
  d=json.load(sys.stdin);print('ready=%s seq=%s boots=%s'%(d.get('ready'),d.get('seq'),d.get('boot_count')))
except Exception: print('health=NONE')")
  echo "$(date -u +%H:%M:%S) $h hub_pid=$($A shell pidof $PKG:hub | tr -d '\r')" \
    "deep=$($A shell dumpsys deviceidle get deep | tr -d '\r')" \
    "light=$($A shell dumpsys deviceidle get light | tr -d '\r')" \
    "$($A shell dumpsys power | grep -m1 'mWakefulness=' | tr -d ' \r')" \
    "battery=$($A shell dumpsys battery | grep -m1 ' level:' | tr -d ' \r')" \
    "allowlisted=$($A shell dumpsys deviceidle whitelist | grep -c $PKG)" >> "$S"
}
echo "# soak mode=$MODE minutes=$MINUTES pace_ms=$PACE_MS orders=$ORDERS serial=$SERIAL" > "$S"
$A shell dumpsys battery unplug
[ "$($A shell dumpsys power | grep -m1 'mWakefulness=' | tr -d ' \r')" = "mWakefulness=Awake" ] && $A shell input keyevent KEYCODE_POWER
sample
(cd "$ROOT/packages/hub_core" && dart run bin/load.dart --url https://127.0.0.1:$FWD \
  --secret "$SECRET" --pin "$PIN" --device dev-desktop --run "soak-$MODE-$(date +%s)" \
  --orders $ORDERS --workers 1 --pace-ms $PACE_MS) > "$J" 2>&1 &
P=$!
while kill -0 $P 2>/dev/null; do
  for i in $(seq 1 60); do kill -0 $P 2>/dev/null || break; sleep 5; done
  sample
done
wait $P; RC=$?
sample
$A shell dumpsys battery reset
$A shell cmd deviceidle whitelist -$PKG >/dev/null
echo "# load exit=$RC" >> "$S"
summary "$J"
