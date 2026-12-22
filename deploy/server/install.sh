#!/usr/bin/env bash
# Installs an uploaded Bula release on the server, with automatic rollback.
#
#   sudo /opt/bula/deploy/server/install.sh <version>
#
# Expects in /opt/bula/incoming/ (from deploy/build-images.sh):
#   bula-<version>.tar.gz, bula-deploy-<version>.tar.gz, SHA256SUMS-<version>
#
# Steps: check the checksums; unpack the deploy files over /opt/bula/deploy
# (deploy/.env, the backup key and rclone.conf are kept); load the images;
# back up the database with the running version; switch BULA_VERSION; start;
# wait until the API is healthy. If it is not healthy within the wait, put
# the previous version back and say so. A migration the new version applied
# is NOT undone by the rollback: restore the backup made in step 4 for that
# (docs/DEPLOY.md, Restore).
set -euo pipefail

version="${1:?usage: install.sh <version>}"
[[ "$version" =~ ^[0-9a-f]{7,40}$ ]] || { echo "Bad version: $version" >&2; exit 2; }

root="${BULA_ROOT:-/opt/bula}"
incoming="$root/incoming"
deploy="$root/deploy"
wait_seconds="${BULA_HEALTH_WAIT:-120}"
log() { echo "$(date -u +%FT%TZ) $*"; }

cd "$incoming"
log "Checking checksums of $version"
sha256sum -c "SHA256SUMS-$version"

log "Unpacking deploy files into $deploy (keeping .env and keys)"
mkdir -p "$deploy"
tar -xzf "bula-deploy-$version.tar.gz" -C "$root"
[[ -f "$deploy/.env" ]] || {
  echo "No $deploy/.env: copy .env.example to .env and fill it in first." >&2
  exit 1
}
chmod 600 "$deploy/.env"

log "Loading images"
gunzip -c "bula-$version.tar.gz" | docker load

cd "$deploy"
previous="$(sed -n 's/^BULA_VERSION=//p' .env)"
# An --api-only release carries no backup image: keep the current one.
if ! docker image inspect "bula-backup:$version" >/dev/null 2>&1; then
  [[ -n "$previous" ]] || { echo "The first release must include the backup image (build without --api-only)." >&2; exit 1; }
  docker tag "bula-backup:$previous" "bula-backup:$version"
fi
compose() { docker compose --env-file .env "$@"; }

set_version() {
  if grep -q '^BULA_VERSION=' .env; then
    sed -i "s/^BULA_VERSION=.*/BULA_VERSION=$1/" .env
  else
    echo "BULA_VERSION=$1" >> .env
  fi
}

healthy() {
  local id status i
  for ((i = 0; i < wait_seconds; i += 5)); do
    id="$(compose ps -q bula-api)"
    if [[ -n "$id" ]]; then
      status="$(docker inspect --format '{{.State.Health.Status}}' "$id" 2>/dev/null || true)"
      [[ "$status" == healthy ]] && return 0
    fi
    sleep "${BULA_HEALTH_STEP:-5}"
  done
  return 1
}

if [[ -n "$previous" && "$previous" != "$version" ]] && [[ -n "$(compose ps -q bula-db)" ]]; then
  log "Backing up the database with $previous before switching"
  compose --profile backup run --rm bula-backup
fi

log "Starting $version (previous: ${previous:-none})"
set_version "$version"
compose up -d --no-build bula-db bula-api

if healthy; then
  log "OK: $version is healthy"
  # Keep the three newest Bula images of each kind; remove older ones.
  for repo in bula-api bula-backup; do
    docker images "$repo" --format '{{.Tag}} {{.CreatedAt}}' | sort -k2 -r |
      awk 'NR > 3 {print $1}' | while read -r tag; do
        [[ "$tag" == "$version" || "$tag" == "$previous" ]] && continue
        docker rmi "$repo:$tag" >/dev/null || true
      done
  done
  exit 0
fi

log "FAILED: $version did not become healthy within ${wait_seconds}s"
compose logs --tail 50 bula-api || true
if [[ -z "$previous" || "$previous" == "$version" ]]; then
  log "No previous version to go back to."
  exit 1
fi
log "Rolling back to $previous"
set_version "$previous"
compose up -d --no-build bula-api
if healthy; then
  log "Rolled back: $previous is running again. If $version applied a migration, restore the backup made above (docs/DEPLOY.md)."
else
  log "Rollback did not become healthy either. Restore the backup made above (docs/DEPLOY.md)."
fi
exit 1
