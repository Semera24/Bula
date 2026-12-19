# Real outage between PC client and hub: cut-able proxy destroys every open
# connection at 3 s and 9 s for 4 s each, refusing new ones meanwhile.
SERIAL=${SERIAL:-emulator-5554}; source "$(dirname "$0")/common.sh"
$A forward tcp:18443 tcp:8443 >/dev/null
(cd "$ROOT/packages/hub_core" && dart run bin/cutproxy.dart --listen 18444 --target 18443 --cuts 3000:4000,9000:4000) > "$OUT/08_fault_network_proxy.log" 2>&1 & PROXY=$!
sleep 2
(cd "$ROOT/packages/hub_core" && dart run bin/load.dart --url https://127.0.0.1:18444 --secret "$SECRET" --pin "$PIN" --orders 250) > "$OUT/08_fault_network.json" 2>&1
kill $PROXY 2>/dev/null
cat "$OUT/08_fault_network_proxy.log"; summary "$OUT/08_fault_network.json"
