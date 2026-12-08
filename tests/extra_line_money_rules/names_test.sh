#!/usr/bin/env bash
# The database names of tests/extra_line_money_rules/run.sh (CodeAnt on #288): a valid ZT_DB of any allowed length (up
# to the 41 characters zella_require_isolated takes) must give a drift copy name that fits too, so the run never aborts
# at its drift section; both names are checked before anything is built. A ZT_DB of 41 characters runs the whole suite
# (without the fake Stripe flow, ZT_NO_FAKE=1: it needs deno and has no database name of its own). As
# tests/plan_catalog_lock/names_test.sh: isolated server only (QA-1); anything the suite left under this run's names is
# recorded by OID and dropped at exit by #288's own handler (tests/lib/isolated_guard.sh); a failed lookup or a failed
# drop fails this test.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
R=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-12)
LONG="zxrn_${R}_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"; LONG=${LONG:0:41}   # 41 characters, the most a test name may have
[ ${#LONG} = 41 ] || { echo "FAIL could not make a 41 character name"; exit 1; }
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$LONG" || exit 1
zella_install_cleanup_trap
PFX="zxrn_${R}"
named() { "${PQ[@]}" -c "select datname from pg_database where left(datname, ${#PFX}) = '$PFX'"; }   # fails when the lookup failed
pre=$(named) || { echo "REFUSED: whether databases named $PFX* exist could not be checked; nothing was run"; exit 1; }
[ -z "$pre" ] || { echo "REFUSED: databases named $PFX* already exist ($pre); this run neither uses nor removes them"; exit 1; }

# a name that can't be one is refused before anything is built (nothing made under it)
BAD="zxrn_${R}_Bad"
out=$(ZT_DB=$BAD ZT_NO_FAKE=1 timeout 300 bash "$REPO/tests/extra_line_money_rules/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: '$BAD' is not a test database name"* && "$out" != *build_live* ]] && [ -z "$(named)" ] \
  && ok "a ZT_DB that isn't a test name is refused before anything is built" || bad "bad ZT_DB (rc $rc): $(echo "$out" | head -2)"

# the fake Stripe flow (fake_flow_test.ts) runs only on a database whose name starts with zxrules: any other ZT_DB is
# refused up front, before anything is built, unless the fake flow is off (ZT_NO_FAKE=1; the reviews of 10bdb5e5)
OTHER="zxrn_${R}_other"
out=$(ZT_DB=$OTHER timeout 300 bash "$REPO/tests/extra_line_money_rules/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: the fake Stripe flow runs only on a database named zxrules"* ]] && [ -z "$(named)" ] \
  && ok "a ZT_DB the fake Stripe flow won't take is refused before anything is built" || bad "ZT_DB without zxrules (rc $rc): $(echo "$out" | grep -m2 -E 'REFUSED|FAIL')"

out=$(ZT_DB=$LONG ZT_NO_FAKE=1 timeout 1800 bash "$REPO/tests/extra_line_money_rules/run.sh" 2>&1); rc=$?
if left=$(named); then
  for n in $left; do zella_own_db_track "$ZPG_HOST" "$ZPG_PORT" "$n" || bad "$n, left by the suite, could not be recorded by its OID"; done
else
  bad "whether the suite left databases named $PFX* could not be checked"
fi
[[ "$out" != *"is not a test database name"* && "$out" != *"could not make this run's drift copy"* ]] \
  && ok "a 41 character ZT_DB gives a drift copy name that fits" || bad "a derived name didn't fit: $(echo "$out" | grep -m1 -E "is not a test database name|drift copy")"
[[ "$out" == *"PASS R1-R7 file and rollback refuse a function changed by hand"* ]] \
  && ok "and the drift section ran on the copy" || bad "the drift section didn't run: $(echo "$out" | grep -m2 -E 'drift')"
[ $rc = 0 ] && ok "and the whole suite runs to the end (rc 0)" || bad "the suite stopped (rc $rc): $(echo "$out" | grep -E 'FAIL|REFUSED' | head -3)"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
