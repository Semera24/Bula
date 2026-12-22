#!/usr/bin/env bash
# Tests install.sh without Docker: a fake `docker` plays the server.
# Scenarios: first install, healthy upgrade (with backup first), a version
# that never becomes healthy (rolled back), and a tampered upload (refused
# before anything is loaded). Run: bash deploy/server/test-install.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
root="$work/opt"
bin="$work/bin"
mkdir -p "$root/incoming" "$bin"
calls="$work/docker.log"

# The fake docker: healthy unless the running version is listed in BAD.
cat > "$bin/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$FAKE_LOG"
args=" $* "
case "$args" in
  *" load "*) cat > /dev/null ;;
  *" ps -q bula-api "*) echo "api-container" ;;
  *" ps -q bula-db "*) [[ -f "$FAKE_DB_UP" ]] && echo "db-container" ;;
  *" up -d "*) touch "$FAKE_DB_UP" ;;
  *" image inspect bula-backup:"*) [[ -f "$FAKE_NO_BACKUP" ]] && exit 1 ;;
  *" inspect "*)
    v="$(sed -n 's/^BULA_VERSION=//p' "$FAKE_ENV")"
    if [[ " $FAKE_BAD " == *" $v "* ]]; then echo starting; else echo healthy; fi ;;
esac
exit 0
EOF
chmod +x "$bin/docker"

release() { # make an upload for version $1 (corrupt it when $2 = tamper)
  local v="$1"
  echo "images of $v" | gzip > "$root/incoming/bula-$v.tar.gz"
  (cd "$repo" && tar -czf "$root/incoming/bula-deploy-$v.tar.gz" \
    deploy/compose.yaml deploy/server deploy/.env.example)
  (cd "$root/incoming" && sha256sum "bula-$v.tar.gz" "bula-deploy-$v.tar.gz" > "SHA256SUMS-$v")
  if [[ "${2:-}" == tamper ]]; then echo "extra" | gzip >> "$root/incoming/bula-$v.tar.gz"; fi
}

run() { # install version $1; prints the exit code
  set +e
  PATH="$bin:$PATH" BULA_ROOT="$root" BULA_HEALTH_WAIT=10 BULA_HEALTH_STEP=0 \
    FAKE_LOG="$calls" FAKE_ENV="$root/deploy/.env" FAKE_DB_UP="$work/db-up" \
    FAKE_NO_BACKUP="$work/no-backup" \
    FAKE_BAD="${BAD:-}" bash "$here/install.sh" "$1" > "$work/out.log" 2>&1
  local code=$?
  set -e
  echo "$code"
}

fail() { echo "FAIL: $*"; cat "$work/out.log"; exit 1; }
version() { sed -n 's/^BULA_VERSION=//p' "$root/deploy/.env"; }

# The owner's settings exist before the first install.
mkdir -p "$root/deploy"
printf 'BULA_DB_OWNER_PASSWORD=x\nBULA_API_PASSWORD=y\n' > "$root/deploy/.env"

release aaaaaaa
[[ "$(run aaaaaaa)" == 0 ]] || fail "first install"
[[ "$(version)" == aaaaaaa ]] || fail "version after first install"
grep -q "BULA_API_PASSWORD=y" "$root/deploy/.env" || fail ".env settings kept"
grep -q "profile backup run" "$calls" && fail "no backup on a first install"
echo "PASS first install"

: > "$calls"
release bbbbbbb
[[ "$(run bbbbbbb)" == 0 ]] || fail "healthy upgrade"
[[ "$(version)" == bbbbbbb ]] || fail "version after upgrade"
grep -q "profile backup run --rm bula-backup" "$calls" || fail "backup before the switch"
backup_line="$(grep -n 'profile backup run' "$calls" | cut -d: -f1)"
up_line="$(grep -n 'up -d --no-build' "$calls" | head -1 | cut -d: -f1)"
(( backup_line < up_line )) || fail "backup must run before the new version starts"
echo "PASS upgrade (backed up first)"

: > "$calls"
release ccccccc
BAD=ccccccc
[[ "$(run ccccccc)" == 1 ]] || fail "unhealthy version must fail"
[[ "$(version)" == bbbbbbb ]] || fail "rolled back to bbbbbbb"
grep -q "Rolled back: bbbbbbb is running again" "$work/out.log" || fail "rollback message"
echo "PASS unhealthy version rolled back"
BAD=

: > "$calls"
release ddddddd tamper
[[ "$(run ddddddd)" != 0 ]] || fail "tampered upload must be refused"
grep -q " load" "$calls" && fail "nothing loaded from a tampered upload"
[[ "$(version)" == bbbbbbb ]] || fail "version unchanged after a tampered upload"
echo "PASS tampered upload refused"

# An --api-only release: the running backup image is re-tagged.
: > "$calls"
release eeeeeee
touch "$work/no-backup"
[[ "$(run eeeeeee)" == 0 ]] || fail "api-only upgrade"
grep -q "tag bula-backup:bbbbbbb bula-backup:eeeeeee" "$calls" || fail "backup image re-tagged"
rm "$work/no-backup"
echo "PASS api-only release keeps the backup image"

[[ "$(run 'bad;rm')" == 2 ]] || fail "bad version name"
echo "PASS bad version name refused"
echo "install.sh: all scenarios passed"
