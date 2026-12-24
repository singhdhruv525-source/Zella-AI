#!/usr/bin/env bash
# Checks that build_live.sh --until refuses a name that is not literally a file of sql/, before it builds anything.
# The name is never treated as a pattern: zella_stripe_pipel.ne must not match the manifest entry zella_stripe_pipeline.
# ZLIVE_PENDING takes file names of sql/ only, and says so before anything is built: never a pattern, never a path out of sql/.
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
  elif grep -q 'does not exist' <<< "$out"; then
    echo "PASS build_live: $1"
  else
    echo "FAIL build_live: $1 (refused for another reason: $(echo "$out" | head -1))"; fails=$((fails + 1))
  fi
}
refused "a name with a regex dot is not matched as a pattern" 'zella_stripe_pipel.ne'
refused "a regex wildcard is not matched as a pattern"         '.*'
refused "a name with no file is refused"                       'zella_no_such_migration'
pending_refused() {   # pending_refused <label> <ZLIVE_PENDING>
  local out
  if out=$(ZLIVE_PENDING=$2 "$HERE/build_live.sh" "$DB" 2>&1); then echo "FAIL build_live: $1 (accepted)"; fails=$((fails + 1))
  elif grep -q 'ZLIVE_PENDING takes names' <<< "$out"; then echo "PASS build_live: $1"
  else echo "FAIL build_live: $1 (refused for another reason: $(head -1 <<< "$out"))"; fails=$((fails + 1)); fi
}
pending_refused "a pending name that leaves sql/ is refused"            'zella_slot_seconds ../tests/lib/live_businesses'
pending_refused "a pending name with a regex wildcard is refused"       'zella_.*'
pending_refused "a pending name that would be a list of files is refused" '*'
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB" > /dev/null 2>&1
[ "$fails" = 0 ]
