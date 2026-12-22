#!/usr/bin/env bash
# Tests monitor.sh without a server: health answers from files, a fake
# docker, a fake /proc/meminfo, backup folders with set file times.
# Run: bash deploy/server/test-monitor.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/backups" "$work/state"
alerts="$work/alerts.log"

cat > "$work/bin/docker" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == *health=unhealthy* && -f "$FAKE_UNHEALTHY" ]] && echo bula-bula-api-1
exit 0
EOF
chmod +x "$work/bin/docker"
# curl wants a native path on Windows (Git Bash); on Linux the same path.
url_dir="$work"
command -v cygpath >/dev/null && url_dir="$(cygpath -m "$work")"
echo '{"status":"ok"}' > "$work/ok.json"
echo '{"status":"unavailable"}' > "$work/bad.json"
meminfo() { printf 'MemTotal: 4000000 kB\nMemAvailable: %s kB\n' "$1" > "$work/meminfo"; }

now=$(date +%s)
conf="$work/conf"
cat > "$conf" <<EOF
HEALTH_URLS="file://$url_dir/ok.json"
BACKUP_DIRS="$work/backups"
MEMINFO="$work/meminfo"
DISK_MAX_PCT=101
STATE_DIR="$work/state"
ALERT_CMD="cat >> $alerts; echo >> $alerts"
EOF

run() {
  set +e
  PATH="$work/bin:$PATH" BULA_MONITOR_CONF="$conf" NOW="$now" \
    FAKE_UNHEALTHY="$work/unhealthy" bash "$here/monitor.sh" > "$work/out" 2>&1
  local code=$?
  set -e
  echo "$code"
}
fail() { echo "FAIL: $*"; cat "$work/out"; echo "alerts:"; cat "$alerts" 2>/dev/null; exit 1; }
alert_count() { grep -c . "$alerts" 2>/dev/null || echo 0; }

meminfo 2000000
touch -d "@$((now - 3600))" "$work/backups/bula-1.dump.gpg"
[[ "$(run)" == 0 ]] || fail "all good must pass"
grep -q " OK" "$work/out" || fail "OK line"
[[ "$(alert_count)" == 0 ]] || fail "no alert when all is well"
echo "PASS all good, no alert"

# Several problems at once: one alert naming each.
sed -i "s|ok.json|bad.json|" "$conf"
meminfo 200000
touch "$work/unhealthy"
touch -d "@$((now - 30 * 3600))" "$work/backups/bula-1.dump.gpg"
[[ "$(run)" == 1 ]] || fail "problems must fail"
for word in "UNHEALTHY file://" "MEMORY only 5% available" "CONTAINER bula-bula-api-1" "BACKUP newest" "is 30h old"; do
  grep -q "$word" "$alerts" || fail "alert should name: $word"
done
[[ "$(alert_count)" == 1 ]] || fail "one alert"
echo "PASS problems found and alerted once"

# Same problems 5 minutes later: no repeat.
now=$((now + 300))
[[ "$(run)" == 1 ]] || fail "still failing"
[[ "$(alert_count)" == 1 ]] || fail "no repeat alert within a day"
echo "PASS no repeat within a day"

# A day later, still broken: a reminder.
now=$((now + 86400))
touch -d "@$((now - 30 * 3600))" "$work/backups/bula-1.dump.gpg"
[[ "$(run)" == 1 ]] || fail "still failing next day"
[[ "$(alert_count)" == 2 ]] || fail "daily reminder"
echo "PASS daily reminder"

# The server down entirely.
sed -i "s|file://$url_dir/bad.json|http://127.0.0.1:9/health|" "$conf"
[[ "$(run)" == 1 ]] || fail "down must fail"
grep -q "DOWN http://127.0.0.1:9/health" "$alerts" || fail "down named"
echo "PASS server down detected"

# Fixed: one FIXED message, then quiet.
sed -i "s|http://127.0.0.1:9/health|file://$url_dir/ok.json|" "$conf"
meminfo 2000000
rm "$work/unhealthy"
touch -d "@$((now - 600))" "$work/backups/bula-2.dump.gpg"
before=$(alert_count)
[[ "$(run)" == 0 ]] || fail "fixed must pass"
grep -q "FIXED" "$alerts" || fail "fixed message"
[[ "$(run)" == 0 ]] || fail "still fine"
[[ "$(alert_count)" == $((before + 1)) ]] || fail "one FIXED message only"
echo "PASS recovery reported once"

# Disk threshold.
sed -i "s|DISK_MAX_PCT=101|DISK_MAX_PCT=0|" "$conf"
[[ "$(run)" == 1 ]] || fail "disk over threshold must fail"
grep -q "DISK" "$work/out" || fail "disk named"
echo "PASS disk threshold"
echo "monitor.sh: all scenarios passed"
