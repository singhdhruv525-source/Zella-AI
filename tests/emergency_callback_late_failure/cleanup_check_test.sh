#!/usr/bin/env bash
# The cleanup of tests/emergency_callback_late_failure/run.sh never reports a drop as done when it couldn't check it
# (CodeAnt nitpick on #292): after "drop database", the lookup that proves the database is gone must itself succeed. A
# psql wrapper fails the first database lookup made right after a drop, as a dropped connection would; the run must
# then say it could not check the drop and fail, never pass. Isolated server only (QA-1); run-unique names.
# This test's own cleanup (tenant review of #292, P3: it used to drop whatever was under its names, by name, with no
# claim and no recorded OID, and a failed drop didn't fail it): the wrapper records each database the run makes under
# this test's names by its OID right after it is made; once the run has ended, this test claims those names (the same
# session advisory lock every harness here takes, held through the drops) and drops a database only when the name still
# has the OID recorded. A database it can't claim, check or match is kept and named; that, a failed drop or a failed
# lookup after the drop fails this test. The cleanup is checked on its own first, on a name only this test uses.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]{1,20}$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }
DB=zt292cc_$ZSFX; TPL=zt292cc_tpl_$ZSFX; SC=zt292cc_sc_$ZSFX; NAMES=("$DB" "${DB}_w" "${DB}_c" "$TPL")
. "$REPO/tests/lib/isolated_guard.sh"
for n in "${NAMES[@]}" "$SC"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "${NAMES[@]}" "$SC"; do o=$(dboid "$n") && [ -z "$o" ] || { echo "REFUSED: $n already exists, or could not be checked"; exit 1; }; done
WRAP=$(mktemp -d); MADE=$WRAP/made; : > "$MADE"
recorded() { awk -v n="$1" '$1 == n { o = $2 } END { print o }' "$MADE"; }   # the last OID recorded under a name
# $1 a name: drops it only when it still has the OID this test recorded for it; 1 when it is kept or can't be proved gone
dropleft() { local o rec
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; it is kept"; return 1; }
  [ -n "$o" ] || return 0
  rec=$(recorded "$1")
  [ -n "$rec" ] || { echo "FAIL cleanup: $1 has no recorded OID from this test; it is kept"; return 1; }
  [ "$o" = "$rec" ] || { echo "FAIL cleanup: $1 is not the database this test's run made (OID $o, made $rec); it is kept"; return 1; }
  "${PQ[@]}" -c "comment on database \"$1\" is null" -c "alter database \"$1\" is_template false" -c "drop database \"$1\" with (force)" > /dev/null 2>&1 \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked after the drop; check it by this exact name"; return 1; }
  [ -z "$o" ] || { echo "FAIL cleanup: $1 is still there after the drop; drop it by this exact name"; return 1; }; }
# the names, claimed in one session held until the drops are done (a run still holding one is never cleaned under)
claimdrop() { local n r=0 got
  coproc CL { exec "${PQ[@]}"; }
  for n in "$@"; do
    got=""; { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));" >&"${CL[1]}"; } 2> /dev/null
    read -r -t 10 got <&"${CL[0]}" 2> /dev/null
    if [ "$got" = t ]; then dropleft "$n" || r=1
    else echo "FAIL cleanup: could not claim $n ('$got'); nothing under it is dropped"; r=1; fi
  done
  kill "$CL_PID" 2> /dev/null; wait "$CL_PID" 2> /dev/null; return $r; }
cleanup() { local rc=$?; claimdrop "${NAMES[@]}" "$SC" || rc=1; rm -rf "$WRAP"; exit $rc; }
trap cleanup EXIT

# 0. the cleanup on its own, on $SC (a name only this test uses): a database under the name that this test's run didn't
#    make (no OID recorded, or another OID) is kept and fails the cleanup; the one recorded is dropped; a lookup that
#    fails after the drop fails it, never "dropped"
"${PQ[@]}" -c "create database \"$SC\"" > /dev/null || { echo "FAIL could not make $SC"; exit 1; }
SCO=$(dboid "$SC")
out=$(claimdrop "$SC"); r=$?
[ $r = 1 ] && [[ "$out" == *"$SC has no recorded OID"* ]] && [ "$(dboid "$SC")" = "$SCO" ] && ok "cleanup: a database the run didn't make is kept, and the cleanup fails" || bad "unrecorded: rc $r, $out"
echo "$SC 1" >> "$MADE"; out=$(claimdrop "$SC"); r=$?
[ $r = 1 ] && [[ "$out" == *"$SC is not the database"* ]] && [ "$(dboid "$SC")" = "$SCO" ] && ok "cleanup: a database with another OID than the one recorded is kept, and the cleanup fails" || bad "replaced: rc $r, $out"
echo "$SC $SCO" >> "$MADE"
# (the first lookup, before the drop, is real; the one after it fails, as a dropped connection would)
out=$(dboid() { if [ -e "$WRAP/sc_looked" ]; then return 1; fi; touch "$WRAP/sc_looked"; "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
      claimdrop "$SC"); r=$?
[ $r = 1 ] && [[ "$out" == *"$SC could not be checked after the drop"* ]] && [ -z "$(dboid "$SC")" ] \
  && ok "cleanup: the recorded database is dropped, and a lookup that fails after the drop fails the cleanup" || bad "lookup after drop: rc $r, $out"
"${PQ[@]}" -c "create database \"$SC\"" > /dev/null; echo "$SC $(dboid "$SC")" >> "$MADE"
out=$(claimdrop "$SC"); r=$?
[ $r = 0 ] && [ -z "$(dboid "$SC")" ] && ok "cleanup: the database with the recorded OID is dropped, and the cleanup passes" || bad "recorded: rc $r, $out"

REAL_PSQL=$(command -v psql); export ZT_FLAGS="$WRAP"
NAMES_RE=$(printf '%s|' "${NAMES[@]}"); NAMES_RE=${NAMES_RE%|}
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
# the lookup that proves the run's own drop of ${DB}_w worked (tests/lib/name_claim.sh drops it under its tombstone
# name, ${DB}_w_zd..., then looks its OID up) fails, once; every other call is the real psql. Each database made under
# this test's names is recorded by its OID right after: from the run's own OID lookups, and from a create database.
if [[ "\$*" == *"drop database \\"${DB}_w_zd"* ]]; then "$REAL_PSQL" "\$@"; rc=\$?; touch "\$ZT_FLAGS/dropped"; exit \$rc; fi
if [[ "\$*" == *"select count(*) from pg_database where oid ="* ]] && [ -e "\$ZT_FLAGS/dropped" ] && [ ! -e "\$ZT_FLAGS/failed" ]; then
  touch "\$ZT_FLAGS/failed"; echo "psql: error: connection lost (simulated by cleanup_check_test.sh)" >&2; exit 2
fi
# a lookup of a database's OID under this test's names (the claim library's zclaim_record and the suite's mark(), right
# after each build or copy): its answer is recorded too, since build_live.sh makes the databases with its own psql,
# which this wrapper never sees (#288 reviewer P2)
if [[ "\$*" =~ select\ oid\ from\ pg_database\ where\ datname\ =\ \'($NAMES_RE)\' ]]; then
  n=\${BASH_REMATCH[1]}
  out=\$("$REAL_PSQL" "\$@"); rc=\$?
  [ -z "\$out" ] || printf '%s\n' "\$out"
  [ \$rc = 0 ] && [[ "\$out" =~ ^[0-9]+\$ ]] && echo "\$n \$out" >> "$MADE"
  exit \$rc
fi
"$REAL_PSQL" "\$@"; rc=\$?
if [ \$rc = 0 ] && [[ "\$*" =~ create\ database\ \"($NAMES_RE)\" ]]; then
  n=\${BASH_REMATCH[1]}
  o=\$("$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '\$n'") && [ -n "\$o" ] && echo "\$n \$o" >> "$MADE"
fi
exit \$rc
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZTEST_DB=$DB ZPG_TEMPLATE=$TPL PATH="$WRAP:$PATH" timeout 900 bash "$REPO/tests/emergency_callback_late_failure/run.sh" 2>&1); rc=$?
[ -e "$WRAP/failed" ] && ok "the lookup right after the drop did fail" || bad "the simulated failure never happened"
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: ${DB}_w (OID "*"could not be checked after the drop"* ]] \
  && ok "the run says it could not check the drop, and fails" || bad "a drop it couldn't check passed (rc $rc): $(echo "$out" | grep -m3 -E 'FAIL|passed,')"
[ -n "$(recorded "${DB}_w")" ] && [ -n "$(recorded "$TPL")" ] && ok "every database the run made under this test's names was recorded by its OID" || bad "not recorded: $(tr '\n' ' ' < "$MADE")"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
