#!/usr/bin/env bash
# Builds Bula's server images on a build machine (the Mac, with Docker) and
# packs everything the server needs into one upload. No source code goes
# to the server, and the server downloads nothing from abroad on install.
#
#   deploy/build-images.sh                # from the repository root
#   deploy/build-images.sh --api-only     # everyday release: only bula-api
#                                         # (about 40 MB instead of about 250)
#
# Output in dist/:
#   bula-<version>.tar.gz          images: bula-api, and unless --api-only
#                                  bula-backup, postgres, caddy (docker save)
#   bula-deploy-<version>.tar.gz   deploy/ files: compose, Caddy, db-init,
#                                  server scripts (no source, no secrets)
#   SHA256SUMS-<version>           checksums of both, checked by install.sh
#
# Then: scp dist/*<version>* admin@<server>:/opt/bula/incoming/
#       ssh admin@<server> sudo /opt/bula/deploy/server/install.sh <version>
set -euo pipefail

cd "$(dirname "$0")/.."
full=1
[[ "${1:-}" == "--api-only" ]] && full=0

if [[ -n "$(git status --porcelain)" ]]; then
  echo "The working tree has changes. Commit first: a release is one commit." >&2
  exit 1
fi
version="$(git rev-parse --short=10 HEAD)"
platform="linux/amd64" # Zergaw, AletCloud: x86-64 VPS (D-38)
postgres_image="postgres:17.12-bookworm"
caddy_image="caddy:2.10-alpine"

mkdir -p dist
echo "Building $version for $platform"
docker build --platform "$platform" -f apps/cloud/Dockerfile -t "bula-api:$version" .
images=("bula-api:$version")
if [[ $full == 1 ]]; then
  docker build --platform "$platform" -t "bula-backup:$version" deploy/backup
  images+=("bula-backup:$version")
  docker pull --platform "$platform" "$postgres_image"
  docker pull --platform "$platform" "$caddy_image"
  images+=("$postgres_image" "$caddy_image")
fi

echo "Packing ${images[*]}"
docker save "${images[@]}" | gzip -6 > "dist/bula-$version.tar.gz"
tar -czf "dist/bula-deploy-$version.tar.gz" \
  --exclude='deploy/.env' --exclude='deploy/backup-config/*.asc' \
  --exclude='deploy/backup-config/rclone.conf' \
  deploy/compose.yaml deploy/db-init deploy/backup deploy/server \
  deploy/.env.example deploy/backup-config/README.md

# macOS has shasum, Linux sha256sum; both write the same format.
sha() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
(cd dist && sha "bula-$version.tar.gz" "bula-deploy-$version.tar.gz" \
  > "SHA256SUMS-$version")
ls -lh "dist/"*"$version"*
echo "Upload: scp dist/*$version* admin@<server>:/opt/bula/incoming/"
