# Screen off + forced Doze (deep idle) on the hub device, then 500 commands.
SERIAL=${SERIAL:-emulator-5554}; source "$(dirname "$0")/common.sh"
$A shell input keyevent KEYCODE_SLEEP
sleep 2
$A shell dumpsys battery unplug
$A shell dumpsys deviceidle force-idle
echo "idle state: $($A shell dumpsys deviceidle get deep)  screen: $($A shell dumpsys power | grep -m1 -o 'mWakefulness=[A-Za-z]*')"
sleep 20
desktop "$OUT/11_doze_load.json"
echo "idle state after: $($A shell dumpsys deviceidle get deep)"
$A shell dumpsys deviceidle unforce
$A shell dumpsys battery reset
$A shell input keyevent KEYCODE_WAKEUP
