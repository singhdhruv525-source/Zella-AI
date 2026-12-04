#!/usr/bin/env bash
# Checks that build_live.sh --until refuses a name that is not literally a file of sql/, before it builds anything.
# The name is never treated as a pattern: zella_stripe_pipel.ne must not match the manifest entry zella_stripe_pipeline.
# Runs on the isolated test cluster only (the builder's own guard refuses anything else).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zbuildlive_test
# the guard in this process too: the builder runs as a child, and the cleanup below is this script's own psql call
. "$HERE/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
fails=0
refused() {   # refused <label> <name>
  local out
  if out=$("$HERE/build_live.sh" "$DB" --until "$2" 2>&1); then
    echo "FAIL build_live: $1 (accepted, built $DB)"; fails=$((fails + 1))
  elif echo "$out" | grep -q 'does not exist'; then
    echo "PASS build_live: $1"
  else
    echo "FAIL build_live: $1 (refused for another reason: $(echo "$out" | head -1))"; fails=$((fails + 1))
  fi
}
refused "a name with a regex dot is not matched as a pattern" 'zella_stripe_pipel.ne'
refused "a regex wildcard is not matched as a pattern"         '.*'
refused "a name with no file is refused"                       'zella_no_such_migration'
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1
[ "$fails" = 0 ]
