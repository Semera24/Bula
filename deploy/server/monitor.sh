#!/usr/bin/env bash
# Server checks for the shared VPS, every 5 minutes from root's cron:
#
#   */5 * * * * /opt/bula/deploy/server/monitor.sh >> /var/log/bula-monitor.log 2>&1
#
# Settings in /etc/bula-monitor.conf (see monitor.conf.example):
#   HEALTH_URLS     apps' health addresses, checked from the outside name,
#                   so HTTPS, Caddy and DNS are checked too
#   BACKUP_DIRS     folders whose newest file must be under BACKUP_MAX_HOURS
#   CERT_HOSTS      names whose certificate must be valid 14 more days
#   ALERT_CMD       a command that gets the message on stdin (email, SMS
#                   gateway, chat bot). Messages hold only check names and
#                   numbers, never customer data.
#
# Alerts go out when the set of problems changes (new or fixed), and once
# a day while a problem stays. Everything is also written to the log.
set -uo pipefail

conf="${BULA_MONITOR_CONF:-/etc/bula-monitor.conf}"
# shellcheck disable=SC1090
[[ -f "$conf" ]] && . "$conf"
HEALTH_URLS="${HEALTH_URLS:-}"
BACKUP_DIRS="${BACKUP_DIRS:-}"
BACKUP_MAX_HOURS="${BACKUP_MAX_HOURS:-26}"
CERT_HOSTS="${CERT_HOSTS:-}"
DISK_MAX_PCT="${DISK_MAX_PCT:-80}"
MEM_MIN_PCT="${MEM_MIN_PCT:-15}"
ROOT_FS="${ROOT_FS:-/}"
MEMINFO="${MEMINFO:-/proc/meminfo}"
STATE_DIR="${STATE_DIR:-/var/lib/bula-monitor}"
ALERT_CMD="${ALERT_CMD:-}"
NOW="${NOW:-$(date +%s)}"

problems=()
add() { problems+=("$1"); }

# 1. The apps answer, through HTTPS and Caddy.
for url in $HEALTH_URLS; do
  body="$(curl -fsS --max-time 15 "$url" 2>/dev/null)" || { add "DOWN $url"; continue; }
  [[ "$body" == *'"status":"ok"'* || "$body" == *'"ok":true'* ]] || add "UNHEALTHY $url"
done

# 2. Disk.
used="$(df --output=pcent "$ROOT_FS" 2>/dev/null | tail -1 | tr -dc '0-9')"
[[ -n "$used" && "$used" -ge "$DISK_MAX_PCT" ]] && add "DISK ${used}% used on $ROOT_FS"

# 3. Memory left (MemAvailable / MemTotal).
if [[ -r "$MEMINFO" ]]; then
  free_pct="$(awk '/^MemTotal:/ {t = $2} /^MemAvailable:/ {a = $2} END {if (t) print int(a * 100 / t)}' "$MEMINFO")"
  [[ -n "$free_pct" && "$free_pct" -lt "$MEM_MIN_PCT" ]] && add "MEMORY only ${free_pct}% available"
fi

# 4. Containers that are unhealthy or restarting.
if command -v docker >/dev/null; then
  bad="$(docker ps --filter health=unhealthy --format '{{.Names}}' 2>/dev/null)
$(docker ps --filter status=restarting --format '{{.Names}}' 2>/dev/null)"
  for c in $bad; do add "CONTAINER $c unhealthy or restarting"; done
fi

# 5. Backups are fresh.
for d in $BACKUP_DIRS; do
  newest="$(find "$d" -maxdepth 1 -type f -printf '%T@\n' 2>/dev/null | sort -n | tail -1)"
  if [[ -z "$newest" ]]; then
    add "BACKUP none in $d"
  else
    age=$(((NOW - ${newest%.*}) / 3600))
    ((age >= BACKUP_MAX_HOURS)) && add "BACKUP newest in $d is ${age}h old"
  fi
done

# 6. Certificates are valid 14 more days.
for host in $CERT_HOSTS; do
  end="$(echo | timeout 15 openssl s_client -connect "$host:443" -servername "$host" 2>/dev/null |
    openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2)"
  if [[ -z "$end" ]]; then
    add "CERT $host could not be read"
  elif (( $(date -d "$end" +%s) - NOW < 14 * 86400 )); then
    add "CERT $host expires $end"
  fi
done

# Report: alert on change, or daily while something stays wrong.
mkdir -p "$STATE_DIR"
current="$(printf '%s\n' "${problems[@]}" | sort)"
previous="$(cat "$STATE_DIR/last" 2>/dev/null || true)"
last_alert="$(cat "$STATE_DIR/last_alert" 2>/dev/null || echo 0)"
host="$(hostname)"
stamp="$(date -u -d "@$NOW" +%FT%TZ 2>/dev/null || date -u +%FT%TZ)"

if [[ -z "$current" ]]; then
  echo "$stamp OK"
  message=""
  [[ -n "$previous" ]] && message="[$host] FIXED: all checks pass again."
else
  printf '%s PROBLEM %s\n' "$stamp" "${problems[@]}"
  message=""
  if [[ "$current" != "$previous" ]] || ((NOW - last_alert >= 86400)); then
    message="[$host] $(printf '%s; ' "${problems[@]}")"
  fi
fi
printf '%s' "$current" > "$STATE_DIR/last"
if [[ -n "$message" ]]; then
  echo "$NOW" > "$STATE_DIR/last_alert"
  echo "$stamp ALERT $message"
  command -v logger >/dev/null && logger -t bula-monitor "$message"
  if [[ -n "$ALERT_CMD" ]]; then echo "$message" | bash -c "$ALERT_CMD" || echo "$stamp alert command failed"; fi
fi
[[ -z "$current" ]]
