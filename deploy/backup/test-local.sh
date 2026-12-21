#!/usr/bin/env bash
# scripts/check.ps1 step: test-backup.sh on the laptop's PostgreSQL, against
# the made-up café database the cloud tests leave behind. Skips (exit 0)
# without the git-ignored .env.postgres-dev, like the database tests.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
if [[ ! -f "$root/.env.postgres-dev" ]]; then
  echo "test-local: no .env.postgres-dev, skipped"
  exit 0
fi
set -a
# shellcheck disable=SC1091
. "$root/.env.postgres-dev"
set +a
for d in "/c/Program Files/PostgreSQL/17/bin" "/usr/lib/postgresql/17/bin"; do
  [[ -d "$d" ]] && PATH="$d:$PATH"
done
export PATH
exec bash "$root/deploy/backup/test-backup.sh" "${1:-bula_cloud_owner_test}"
