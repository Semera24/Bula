# Reboots the hub device and measures reboot command -> hub answering
# /v1/health; then checks seq/committed survived and runs 500 more commands.
SERIAL=${SERIAL:-emulator-5554}; source "$(dirname "$0")/common.sh"
before=$(stats); echo "before: $before"
T0=$(date +%s%3N)
$A reboot
$A wait-for-device
T1=$(date +%s%3N)
until $A shell getprop sys.boot_completed 2>/dev/null | grep -q 1; do sleep 1; done
T2=$(date +%s%3N)
for i in $(seq 1 240); do $A forward tcp:18443 tcp:8443 >/dev/null 2>&1 && (cd "$ROOT/packages/hub_core" && timeout 10 dart run bin/load.dart --url https://127.0.0.1:18443 --secret "$SECRET" --pin "$PIN" --wait-health 2>/dev/null | grep -q "\"health_after_ms\":[0-9]") && break; sleep 1; done
T3=$(date +%s%3N)
after=$(stats); echo "after:  $after"
echo "{\"reboot_to_adb_ms\":$((T1-T0)),\"reboot_to_boot_completed_ms\":$((T2-T0)),\"reboot_to_hub_health_ms\":$((T3-T0)),\"boot_completed_to_hub_ms\":$((T3-T2))}" | tee "$OUT/10_reboot_timing.json"
$A logcat -d -v uptime -s BulaHub:* flutter:* | grep -E "BulaHub|hub_started" | tee "$OUT/10_reboot.log"
desktop "$OUT/10_after_reboot_load.json"
