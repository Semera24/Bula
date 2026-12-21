#!/usr/bin/env bash
# Proves a backup can be restored (W4 "done when"): makes a throwaway key
# pair, backs up database $1 with backup.sh, restores it into a new
# database with restore.sh, and checks that every table has the same rows
# (count and checksum) in both. Then drops the copy and the keys.
#
#   PG* variables for a role that may create databases, then:
#   deploy/backup/test-backup.sh <database>
#
# Run on the laptop (local PostgreSQL) and on the VPS on hosting day.
set -euo pipefail
# Same bytes on every machine (psql on Windows defaults to the code page).
export PGCLIENTENCODING=UTF8
src="${1:?usage: test-backup.sh <database to back up>}"
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
copy="bula_restore_check_$$"
cleanup() {
  psql -X -q -d postgres -c "DROP DATABASE IF EXISTS $copy" </dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

# A throwaway key without passphrase, for this test only.
mkdir -p "$work/gpg" "$work/empty"
chmod 700 "$work/gpg" "$work/empty"
gpg --batch --quiet --homedir "$work/gpg" --pinentry-mode loopback \
  --passphrase '' --quick-gen-key 'Bula restore check <check@example.test>' \
  default default 1d
gpg --batch --quiet --homedir "$work/gpg" --armor --export > "$work/public.asc"
gpg --batch --quiet --homedir "$work/gpg" --armor --pinentry-mode loopback \
  --passphrase '' --export-secret-keys > "$work/secret.asc"

PGDATABASE="$src" BULA_BACKUP_KEY="$work/public.asc" \
  BULA_BACKUP_DIR="$work/backups" BULA_BACKUP_REMOTE= \
  bash "$here/backup.sh" 2> >(grep -v 'WARNING no BULA_BACKUP_REMOTE' >&2)
file="$(ls "$work"/backups/bula-*.dump.gpg)"

# The backup must not be readable without the key.
if gpg --batch --homedir "$work/empty" --decrypt "$file" >/dev/null 2>&1; then
  echo "test-backup: FAIL the backup opened without the private key" >&2
  exit 1
fi
if grep -aq 'schema_version' "$file"; then
  echo "test-backup: FAIL plain text found in the backup file" >&2
  exit 1
fi

BULA_BACKUP_SECRET_KEY="$work/secret.asc" \
  bash "$here/restore.sh" "$file" "$copy" < /dev/null

# Same rows, table by table.
sums() {
  psql -X -At -d "$1" </dev/null -c "
    SELECT string_agg(format(
      'SELECT %L || ''|'' || count(*) || ''|'' || coalesce(md5(string_agg(t::text, '','' ORDER BY t::text)), '''') FROM public.%I t',
      tablename, tablename), ' UNION ALL ' ORDER BY tablename)
    FROM pg_tables WHERE schemaname = 'public'" \
  | psql -X -At -d "$1"
}
sums "$src" > "$work/a.txt"
sums "$copy" > "$work/b.txt"
tables="$(wc -l < "$work/a.txt" | tr -d ' ')"
rows="$(awk -F'|' '{n += $2} END {print n}' "$work/a.txt")"
if ! diff -q "$work/a.txt" "$work/b.txt" >/dev/null; then
  echo "test-backup: FAIL the restored copy differs:" >&2
  diff "$work/a.txt" "$work/b.txt" | cut -d'|' -f1,2 >&2
  exit 1
fi
echo "test-backup: PASS $tables tables, $rows rows, same count and checksum"
