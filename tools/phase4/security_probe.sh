#!/usr/bin/env bash
# Phase 4 security probe against a LOCAL Bula server with the made-up test
# database (bula_cloud_owner_test). Never point it at production: it locks
# a test account and uses up the sign-in limit.
#
#   bash tools/phase4/security_probe.sh 8093
set -uo pipefail
port="${1:-8093}"
base="http://127.0.0.1:$port"
pass=0 fail=0
ok() { echo "PASS $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }
check() { if [[ "$2" == "$3" ]]; then ok "$1 ($2)"; else bad "$1: got $2, want $3"; fi; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
hdr() { curl -s -D - -o /dev/null "$@" | tr -d '\r'; }

h="$(hdr "$base/owner/login")"
for want in "content-security-policy: default-src 'none'; script-src 'self'" \
  "x-frame-options: DENY" "x-content-type-options: nosniff" \
  "referrer-policy: same-origin" "cache-control: no-store" "x-robots-tag: noindex"; do
  grep -qi "^${want}" <<< "$h" && ok "header $want" || bad "header missing: $want"
done
grep -qi "^server:" <<< "$h" && bad "server software named in headers" || ok "no Server header"

# Signed in as the made-up owner: cookie flags.
login() { curl -s -i -X POST "$base/api/auth/login" -H 'Content-Type: application/json' \
  -H "X-Forwarded-For: $2" -d "{\"login\":\"$1\",\"password\":\"made-up-passw0rd\"}"; }
r="$(login owner@example.test 192.0.2.10 | tr -d '\r')"
cookie_line="$(grep -i '^set-cookie: bula_session' <<< "$r")"
grep -qi 'httponly' <<< "$cookie_line" && ok "session cookie HttpOnly" || bad "cookie not HttpOnly"
grep -qi 'samesite=strict' <<< "$cookie_line" && ok "session cookie SameSite=Strict" || bad "cookie not SameSite=Strict"
cookie="$(sed 's/^[Ss]et-[Cc]ookie: //; s/;.*//' <<< "$cookie_line")"

# Forms: token and same site required.
check "owner form without token" "$(code -X POST -b "$cookie" -d 'code=x' "$base/owner/subscription")" 403
check "owner form from another site" "$(code -X POST -b "$cookie" -H 'Origin: https://evil.example' -d 'code=x' "$base/owner/subscription")" 403
check "JSON API refuses form posts (CSRF)" "$(code -X POST -b "$cookie" -d 'code=x' "$base/api/me/activate")" 415

# Roles: a manager cannot manage the team.
m="$(login manager@example.test 192.0.2.11 | tr -d '\r' | grep -i '^set-cookie: bula_session' | sed 's/^[Ss]et-[Cc]ookie: //; s/;.*//')"
check "manager opens team page" "$(code -b "$m" "$base/owner/team")" 403
check "manager reads money report" "$(code -b "$m" "$base/api/me/report")" 403

# Not signed in.
check "owner pages need sign-in" "$(code "$base/owner/staff")" 303
check "admin pages need sign-in" "$(code "$base/admin/payments")" 303
check "API needs sign-in" "$(code "$base/api/me")" 401

# Hub uploads need a real token; bodies are capped.
check "hub sync without token" "$(code -X POST -H 'Content-Type: application/json' -d '{}' "$base/api/hub/sync")" 401
check "hub sync with a made-up token" "$(code -X POST -H 'Authorization: Bearer AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' -H 'Content-Type: application/json' -d '{}' "$base/api/hub/sync")" 401
big="$(mktemp)"
{ printf '{"login":"'; head -c 70000 /dev/zero | tr '\0' 'a'; printf '"}'; } > "$big"
check "oversized JSON body" "$(code -X POST -H 'Content-Type: application/json' --data-binary "@$big" "$base/api/auth/login")" 413
rm -f "$big"

# Paths.
check "path trick ../" "$(code --path-as-is "$base/assets/../../etc/passwd")" 404
check "unknown file" "$(code "$base/.env")" 404

# Lockout: 5 wrong passwords lock the account (15 minutes), even with the
# right password afterwards. Uses café B's made-up owner, so a rerun of
# this probe within 15 minutes does not lock the accounts used above.
for i in 1 2 3 4 5; do
  curl -s -o /dev/null -X POST "$base/api/auth/login" -H 'Content-Type: application/json' \
    -H "X-Forwarded-For: 198.51.100.$i" -d '{"login":"owner-b@example.test","password":"wrong-one-123"}'
done
check "locked account refuses the right password" "$(code -X POST "$base/api/auth/login" -H 'Content-Type: application/json' -H 'X-Forwarded-For: 198.51.100.9' -d '{"login":"owner-b@example.test","password":"made-up-passw0rd"}')" 401

# Rate limit: at most 20 sign-in tries per address per 10 minutes; another
# address is not affected (behind the proxy each client counts alone).
last=""
for i in $(seq 1 21); do
  last="$(code -X POST "$base/api/auth/login" -H 'Content-Type: application/json' -H 'X-Forwarded-For: 203.0.113.77' -d '{"login":"nobody@example.test","password":"x-wrong-123"}')"
done
check "21st sign-in try from one address" "$last" 429
check "another address still allowed to try" "$(code -X POST "$base/api/auth/login" -H 'Content-Type: application/json' -H 'X-Forwarded-For: 203.0.113.78' -d '{"login":"nobody@example.test","password":"x-wrong-123"}')" 401

echo "security probe: $pass passed, $fail failed"
[[ $fail == 0 ]]
