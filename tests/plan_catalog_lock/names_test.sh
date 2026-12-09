#!/usr/bin/env bash
# The database names of tests/plan_catalog_lock/run.sh (CodeAnt on #288): a valid ZT_DB of any allowed length (up to
# the 41 characters zella_require_isolated takes) must give a second database name that fits too, so the run never
# aborts half way at its deploy-order section. A ZT_DB of 41 characters runs the whole suite. Isolated server only
# (QA-1); the suite drops what it made, by OID. Anything it left under this run's names is recorded by OID and dropped at
# exit by #288's own handler (tests/lib/isolated_guard.sh): a failed lookup or a failed drop fails this test.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
R=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-12)
LONG="zpcl_names_${R}_xxxxxxxxxxxxxxxxxxxxxxxx"; LONG=${LONG:0:41}   # 41 characters, the most a test name may have
[ ${#LONG} = 41 ] || { echo "FAIL could not make a 41 character name"; exit 1; }
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$LONG" || exit 1
# its databases are its own (conduct 19, QA-1; CodeAnt-prep review on #288): never dropped by name. The suite's two names
# both start with the run-unique PFX, and none may exist before it starts; whatever the suite leaves under them is
# recorded by its OID (zella_own_db_track), and the handler drops only that very database at exit. A failed lookup, a
# failed record or a failed drop fails this test.
zella_install_cleanup_trap
PFX="zpcl_names_${R}"
named() { "${PQ[@]}" -c "select datname from pg_database where left(datname, ${#PFX}) = '$PFX'"; }   # fails when the lookup failed
pre=$(named) || { echo "REFUSED: whether databases named $PFX* exist could not be checked; nothing was run"; exit 1; }
[ -z "$pre" ] || { echo "REFUSED: databases named $PFX* already exist ($pre); this run neither uses nor removes them"; exit 1; }
out=$(ZT_DB=$LONG timeout 1200 bash "$REPO/tests/plan_catalog_lock/run.sh" 2>&1); rc=$?
if left=$(named); then
  for n in $left; do zella_own_db_track "$ZPG_HOST" "$ZPG_PORT" "$n" || bad "$n, left by the suite, could not be recorded by its OID"; done
else
  bad "whether the suite left databases named $PFX* could not be checked"
fi
[[ "$out" != *"is not a test database name"* ]] && ok "a 41 character ZT_DB gives names that all fit" || bad "a derived name didn't fit: $(echo "$out" | grep -m1 'is not a test database name')"
[ $rc = 0 ] && ok "and the whole suite runs to the end (rc 0)" || bad "the suite stopped (rc $rc): $(echo "$out" | grep -E 'FAIL|REFUSED' | head -3)"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
