#!/usr/bin/env bash
# Bula nightly backup (W4).
#
#   pg_dump (custom format) | gpg encrypt for the owner's PUBLIC key
#     -> $BULA_BACKUP_DIR/bula-<UTC time>.dump.gpg
#   then keep $BULA_BACKUP_KEEP_DAYS days on the server, and copy the new
#   file off the server with rclone when $BULA_BACKUP_REMOTE is set.
#
# The server holds only the public key: it can make backups but not read
# them. The private key stays with the owner, offline (docs/DEPLOY.md).
# Database login from the usual PG* variables. Prints no data, no secrets.
set -euo pipefail
# Same bytes on every machine (psql on Windows defaults to the code page).
export PGCLIENTENCODING=UTF8

key="${BULA_BACKUP_KEY:?BULA_BACKUP_KEY: the public key file}"
dir="${BULA_BACKUP_DIR:?BULA_BACKUP_DIR: where backups are kept}"
keep="${BULA_BACKUP_KEEP_DAYS:-14}"
remote="${BULA_BACKUP_REMOTE:-}"

[[ -s "$key" ]] || { echo "backup: no public key at $key" >&2; exit 2; }
[[ "$keep" =~ ^[0-9]+$ ]] || { echo "backup: BULA_BACKUP_KEEP_DAYS must be a number" >&2; exit 2; }
mkdir -p "$dir"

stamp="$(date -u +%Y-%m-%dT%H%M%SZ)"
out="$dir/bula-$stamp.dump.gpg"
part="$out.part"
home="$(mktemp -d)"
cleanup() { rm -rf "$home" "$part"; }
trap cleanup EXIT

# The dump is already compressed (custom format), so gpg does not compress.
pg_dump --format=custom --compress=6 --no-password \
  | gpg --batch --quiet --homedir "$home" --trust-model always \
      --recipient-file "$key" --compress-algo none --encrypt --output "$part"
mv "$part" "$out"

size="$(wc -c < "$out" | tr -d ' ')"
if (( size < 1024 )); then
  echo "backup: $out is only $size bytes; something is wrong" >&2
  exit 1
fi
echo "backup: wrote $(basename "$out") ($size bytes)"

# Old copies on the server. Off-server copies follow the bucket's own
# lifecycle rule (docs/DEPLOY.md), so a broken server cannot delete them.
find "$dir" -maxdepth 1 -name 'bula-*.dump.gpg' -mtime "+$keep" -print -delete \
  | sed 's/^/backup: removed old /'

if [[ -n "$remote" ]]; then
  rclone copy --immutable --no-traverse "$out" "$remote"
  echo "backup: copied off the server to the remote"
else
  echo "backup: WARNING no BULA_BACKUP_REMOTE: this copy is on the server only" >&2
fi
