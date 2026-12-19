# Crashes the hub process (am crash) during a 500-command run; START_STICKY
# must bring it back and the client must finish with no loss/duplicates.
SERIAL=${SERIAL:-emulator-5554}; source "$(dirname "$0")/common.sh"
$A logcat -c
desktop "$OUT/09_fault_crash.json" & P=$!
sleep 4; echo "pid before: $($A shell pidof $PKG)"; $A shell am crash $PKG; echo "crash sent $(date +%T)"
wait $P
echo "pid after: $($A shell pidof $PKG)"
$A logcat -d -s BulaHub:* flutter:* ActivityManager:* | grep -E "BulaHub|hub_started|Scheduling restart of crashed service|$PKG.*(died|crash)" | tail -12 | tee "$OUT/09_fault_crash.log"
