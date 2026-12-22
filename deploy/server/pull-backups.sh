#!/usr/bin/env bash
# Runs on the OWNER'S computer (the Mac), daily: copies the servers'
# encrypted backups to this computer, so a copy exists off the server and
# in Ethiopia (D-38). Never deletes anything here. The files are encrypted
# for the owner's backup key; this computer is also where that key lives,
# so keep the disk encrypted (FileVault) and the computer locked.
#
#   deploy/server/pull-backups.sh guangut@<server> [local folder]
#
# Daily on the Mac: crontab -e
#   30 7 * * * /path/to/Bula/deploy/server/pull-backups.sh guangut@<server> >> ~/BulaBackups/pull.log 2>&1
set -euo pipefail

remote="${1:?usage: pull-backups.sh admin@server [folder]}"
dest="${2:-$HOME/BulaBackups}"
mkdir -p "$dest/bula" "$dest/weraje"
chmod 700 "$dest"

copy() { # server folder → local folder; only new files, never deletes
  rsync -a --ignore-existing --chmod=F600 -e "ssh -o BatchMode=yes" \
    "$remote:$1/" "$2/"
}
copy /opt/bula/backups "$dest/bula"
copy /opt/weraje/data/backups "$dest/weraje" || echo "No Weraje backups folder yet."

newest="$(ls -t "$dest/bula" 2>/dev/null | head -1)"
if [[ -z "$newest" ]]; then
  echo "$(date) WARNING: no Bula backup has been pulled yet." >&2
  exit 1
fi
age_h=$(( ($(date +%s) - $(stat -f %m "$dest/bula/$newest" 2>/dev/null || stat -c %Y "$dest/bula/$newest")) / 3600 ))
echo "$(date) newest Bula backup here: $newest (${age_h}h old), $(ls "$dest/bula" | wc -l | tr -d ' ') files"
if (( age_h > 26 )); then
  echo "WARNING: the newest Bula backup is older than a day: check the server's backup job." >&2
  exit 1
fi
