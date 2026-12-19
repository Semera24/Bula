# BULA-102b F-2 recovery tests (Git Bash).
#   SERIAL=<adb serial> OUT_DIR=<dir> bash fault_watchdog.sh <scenario>
# Scenarios:
#   start         start hub (manual) with BIND (loopback|any), wait ready
#   crash1        crash :hub once, screen side in background; time to ready
#   crash2        crash :hub twice 10 s apart (the F-2 case); time to ready
#   crash_ui      crash the screen process only; hub must keep answering
#   uiwatch       stop the service (left enabled) with the screen visible:
#                 the UI watchdog must restart it
#   alarm         stop the service (left enabled), screen side in background:
#                 only the alarm watchdog can restart it; EXACT=allow|default
#                 sets the SCHEDULE_EXACT_ALARM app-op first
#   crashloop     start with an unbindable address: expect halt after 3
#   restart       manual Restart after a halt; expect ready
#   forcestop     force-stop, wait WAIT_S (default 400) s: expect NO recovery,
#                 then open the app: expect the UI watchdog to recover it
# Health = GET /v1/health through adb forward (PC port FWD, default 18443),
# TLS pinned to the hub key.
# Logs only ids, timings and reason codes.
SERIAL=${SERIAL:-emulator-5554}; source "$(dirname "$0")/common.sh"
BIND=${BIND:-loopback}
SPKI="sha256//$(openssl x509 -in "$APP/assets/certs/hub_cert.pem" -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64)"
# One PC port per device: FWD must differ when two devices are tested at once.
FWD=${FWD:-18443}
$A forward tcp:$FWD tcp:8443 >/dev/null
health() { curl -sk --max-time 2 --pinnedpubkey "$SPKI" https://127.0.0.1:$FWD/v1/health; }
ready() { health | grep -q '"ready":true'; }
now() { date +%s.%N; }
# wait_ready <limit s>: prints seconds until ready, or "timeout"
wait_ready() {
  local t0; t0=$(now)
  while :; do
    ready && { python -c "import sys;print(round(float(sys.argv[2])-float(sys.argv[1]),1))" "$t0" "$(now)"; return 0; }
    python -c "import sys;sys.exit(0 if float(sys.argv[2])-float(sys.argv[1])<float(sys.argv[3]) else 1)" "$t0" "$(now)" "$1" || { echo timeout; return 1; }
    sleep 0.5
  done
}
hubpid() { $A shell pidof $PKG:hub | tr -d '\r'; }
uipid() { $A shell pidof $PKG | tr -d '\r'; }
home() { $A shell input keyevent KEYCODE_HOME; }
events() { $A logcat -d -s BulaHub:I | grep "event " | sed 's/.*event //'; }
log() { echo "$(date -u +%H:%M:%S) $*"; }
exact() { $A shell cmd appops get $PKG SCHEDULE_EXACT_ALARM | tr -d '\r'; }

case "$1" in
start)
  $A logcat -c
  $A shell am start -n $PKG/.MainActivity --es bind "$BIND" --es start_hub 1 >/dev/null
  log "start bind=$BIND ready_after_s=$(wait_ready 60) hub_pid=$(hubpid) ui_pid=$(uipid)"
  log "health $(health)"
  ;;
crash1|crash2)
  home; sleep 2; $A logcat -c
  log "exact_alarm_appop: $(exact)"
  P=$(hubpid); log "hub_pid=$P ui_pid=$(uipid); am crash :hub"
  $A shell am crash "$P" >/dev/null 2>&1
  if [ "$1" = crash2 ]; then
    log "first crash ready_after_s=$(wait_ready 60)"
    sleep 10; P=$(hubpid); log "hub_pid=$P; second am crash :hub"
    $A shell am crash "$P" >/dev/null 2>&1
  fi
  log "ready_after_s=$(wait_ready ${WAIT_S:-400}) hub_pid=$(hubpid)"
  events
  $A logcat -d -s ActivityManager:* | grep -iE "crashed service|too many|bad process|$PKG:hub" | tail -8
  ;;
crash_ui)
  $A shell am start -n $PKG/.MainActivity >/dev/null; sleep 3; $A logcat -c
  HP=$(hubpid); P=$(uipid); log "hub_pid=$HP ui_pid=$P; am crash screen process"
  $A shell am crash "$P" >/dev/null 2>&1
  fails=0; for i in $(seq 1 20); do ready || fails=$((fails+1)); sleep 1; done
  log "20 health polls after UI crash: failures=$fails hub_pid_before=$HP after=$(hubpid)"
  ;;
uiwatch)
  $A logcat -c
  $A shell am start -n $PKG/.MainActivity --es test_stop_service 1 >/dev/null
  log "service stopped (still enabled), screen visible"
  sleep 2; log "ready_after_s=$(wait_ready 90)"
  events
  ;;
alarm)
  [ -n "$EXACT" ] && $A shell cmd appops set $PKG SCHEDULE_EXACT_ALARM "$EXACT"
  log "exact_alarm_appop: $(exact)"
  $A logcat -c
  $A shell am start -n $PKG/.MainActivity --es test_stop_service 1 >/dev/null
  sleep 2; home
  log "service stopped (still enabled), screen side in background"
  log "ready_after_s=$(wait_ready ${WAIT_S:-420})"
  events
  $A shell dumpsys alarm | grep -A3 "et.bula.spike.hub_lan_spike" | grep -E "type=|when|window" | head -4
  ;;
crashloop)
  $A logcat -c
  $A shell am start -n $PKG/.MainActivity --es bind invalid_test --es start_hub 1 >/dev/null
  sleep 25
  log "after 25 s: ready=$(ready && echo yes || echo no) hub_pid=$(hubpid)"
  events
  $A shell dumpsys notification --noredact 2>/dev/null | grep -c "Bula hub stopped" | sed 's/^/alert_notifications=/'
  ;;
restart)
  $A logcat -c
  $A shell am start -n $PKG/.MainActivity --es bind "$BIND" --es start_hub 1 >/dev/null
  log "manual restart ready_after_s=$(wait_ready 60)"
  events
  ;;
forcestop)
  $A logcat -c
  log "force-stop; exact_alarm_appop: $(exact)"
  $A shell am force-stop $PKG
  sleep "${WAIT_S:-400}"
  log "after ${WAIT_S:-400} s: ready=$(ready && echo yes || echo no) hub_pid=$(hubpid)"
  events
  log "open the app (no start extra)"
  $A shell am start -n $PKG/.MainActivity >/dev/null
  log "ready_after_open_s=$(wait_ready 90)"
  events
  ;;
*) echo "unknown scenario"; exit 64 ;;
esac
