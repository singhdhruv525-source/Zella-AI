#!/usr/bin/env bash
# Checks that tests/lib/pending_until.sh refuses (REFUSED, from tests/lib/isolated_guard.sh) before it applies anything
# when the target is not a test database on the isolated test server: a network host, or a name that is not a test
# database name (z..., lower case). Nothing is applied in any of these cases (CodeAnt on #838).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
fails=0
refused() {   # refused <label> <host> <port> <db>
  local out
  if out=$(ZPG_HOST="$2" ZPG_PORT="$3" "$HERE/pending_until.sh" "$4" --all 2>&1); then
    echo "FAIL pending_until: $1 (accepted)"; fails=$((fails + 1))
  elif echo "$out" | grep -q '^REFUSED'; then
    echo "PASS pending_until: $1"
  else
    echo "FAIL pending_until: $1 (stopped for another reason: $(echo "$out" | head -1))"; fails=$((fails + 1))
  fi
}
refused "a network host is refused"                   db.example.invalid 5432 zpending_test
refused "a database name that is not a test one"      /var/lib/postgresql/zella-sec 55433 Production_DB
refused "the maintenance database is refused"          /var/lib/postgresql/zella-sec 55433 postgres_x
[ "$fails" = 0 ]
