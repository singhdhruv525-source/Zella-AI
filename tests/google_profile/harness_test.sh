#!/usr/bin/env bash
# The harness of tests/google_profile/run.sh (CodeAnt nitpick on #267): a run the name claim refuses before it installs
# its exit trap (a malformed name, the database named as its own template) leaves no temporary directory behind. Each
# run gets a TMPDIR of its own, which must be empty afterwards. No database is made: the refusals come before any.
# Isolated server only (QA-1).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:-$REPO/tests/google_profile/run.sh}
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
SFX="$$_$RANDOM"
for case in "a malformed database name:ZT_RUN=Bad_$SFX" "the database named as its own template:ZT_RUN=tpl_$SFX ZPG_TEMPLATE=zgprof_tpl_$SFX"; do
  what=${case%%:*}; envs=${case#*:}
  T=$(mktemp -d) || { echo "FAIL could not make a temporary directory"; exit 1; }
  out=$(env TMPDIR="$T" $envs timeout 120 bash "$SUITE" 2>&1); rc=$?
  [ $rc != 0 ] && [[ "$out" == *REFUSED* ]] && ok "$what: the suite refuses (rc $rc)" || bad "$what: rc $rc: $(echo "$out" | head -2)"
  left=$(find "$T" -mindepth 1 | head -3)
  [ -z "$left" ] && ok "$what: no temporary directory is left behind" || bad "$what: left behind: $left"
  rm -rf "$T"
done
# every timed polling loop of the suite pauses between looks (CodeAnt nitpick on #267): a loop that opens psql back to
# back for up to 60 seconds loads the server and the run. Each "while [ $SECONDS -lt ... ]" body must have a sleep
loops=$(awk '/while \[ \$SECONDS -lt/ { inl = 1; body = ""; next } inl && /^  done/ { n++; if (body !~ /sleep [0-9.]+/) bad++; inl = 0 } inl { body = body $0 } END { print n + 0 "/" bad + 0 }' "$SUITE")
[ "${loops#*/}" = 0 ] && [ "${loops%/*}" -ge 2 ] && ok "every polling loop pauses between looks (${loops%/*} loops)" || bad "polling loops without a pause: $loops (loops/without)"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
