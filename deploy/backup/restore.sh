#!/usr/bin/env bash
# Bula restore (W4): decrypts a backup and loads it into a NEW database.
#
#   restore.sh <bula-....dump.gpg> <new database name>
#
# Needs the owner's PRIVATE key: BULA_BACKUP_SECRET_KEY (a key file; gpg
# asks for its passphrase). Database login from the usual PG* variables,
# as a role that may create databases. Never touches an existing database:
# it refuses when <new database name> exists. Prints counts, no data.
set -euo pipefail
# Same bytes on every machine (psql on Windows defaults to the code page).
export PGCLIENTENCODING=UTF8

file="${1:?usage: restore.sh <backup.dump.gpg> <new database name>}"
target="${2:?usage: restore.sh <backup.dump.gpg> <new database name>}"
secret="${BULA_BACKUP_SECRET_KEY:?BULA_BACKUP_SECRET_KEY: the private key file}"

[[ "$target" =~ ^[a-z_][a-z0-9_]{0,62}$ ]] || {
  echo "restore: database name: lower-case letters, digits and _ only" >&2
  exit 2
}
[[ -s "$file" ]] || { echo "restore: no file $file" >&2; exit 2; }
# Variables work only in SQL read from stdin, not with -c.
exists="$(psql -X -At -d postgres -v name="$target" \
  <<< "SELECT 1 FROM pg_database WHERE datname = :'name'")"
if [[ -n "$exists" ]]; then
  echo "restore: database $target already exists; choose a new name" >&2
  exit 2
fi

home="$(mktemp -d)"
dump="$home/restore.dump"
cleanup() { rm -rf "$home"; }
trap cleanup EXIT
chmod 700 "$home"

gpg --batch --quiet --homedir "$home" --import "$secret"
gpg --quiet --homedir "$home" --output "$dump" --decrypt "$file"

createdb "$target"
# --no-owner: the objects belong to the restoring role. Grants to the API
# role and the row-level security policies are kept.
pg_restore --no-owner --exit-on-error --single-transaction -d "$target" "$dump"
psql -X -At -d "$target" </dev/null -c \
  "SELECT 'restore: schema version ' || domain_version FROM schema_version"
psql -X -At -d "$target" </dev/null -c "
  SELECT 'restore: ' || count(*) || ' tables, '
    || (SELECT count(*) FROM tenant) || ' cafes, '
    || (SELECT count(*) FROM sync_event) || ' synced events'
  FROM pg_tables WHERE schemaname = 'public'"
echo "restore: done into $target"
