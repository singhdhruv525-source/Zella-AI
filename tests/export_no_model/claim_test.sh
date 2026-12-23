#!/usr/bin/env bash
# (NOW=1: the production now part alone, the one that builds from the template)
# The test database names of tests/export_no_model/run.sh (CodeAnt nitpick on #283). Checks:
#   - the template name is claimed whether or not it exists: while another run holds the claim on a template that
#     already exists (a run that has just made it and will drop it at its end), run.sh refuses at once, and builds,
#     drops and makes nothing (it used to see the template as already there, skip the claim, and build from it);
#   - a build that makes the database and the template and then fails leaves neither behind: run.sh records both by OID
#     (they are its own: it claimed both names) and drops them on exit (it used to exit before recording them, so its
#     cleanup kept both);
#   - a database the run made but could not drop fails the run;
#   - a database replaced under the run's name before its cleanup is kept and fails the run (CodeAnt on #283, run.sh:75;
#     it used to be kept with the run still passing), and at the DROP itself the run still holds the claim on the name,
#     so no run that claims names first can replace it in the window between the OID check and the DROP;
#   - a stale template passed in ZPG_TEMPLATE is refused before any build and left exactly as it was (as #292);
#   - KEEP=1 keeps the run's database and template for debugging (CodeAnt nitpick on #283).
# Isolated server only (QA-1). Made-up names, unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }; DB=zenm_cl_$ZSFX; TPL=zenm_cl_tpl_$ZSFX; DB2=zenm_cl_b_$ZSFX; TPL2=zenm_cl_tplb_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL" "$DB2" "$TPL2"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL" "$DB2" "$TPL2"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
WRAP=$(mktemp -d)
# every name here is this test's own (unique to this run): whatever is left under them is dropped, a template unmarked first
cleanup() { local n; kill "${HOLD_PID:-}" 2> /dev/null; rm -rf "$WRAP"
  for n in "$DB" "$TPL" "$DB2" "$TPL2"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap cleanup EXIT

# 1. the template already exists and another run holds its claim (as a run that made it holds it until it drops it)
"${PQ[@]}" -c "create database \"$TPL\"" > /dev/null || { echo "FAIL could not make $TPL"; exit 1; }
TOID=$(dboid "$TPL")
coproc HOLD { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL', 0));" >&"${HOLD[1]}"
got=""; read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = t ] || { echo "FAIL could not take the claim on $TPL: $got"; exit 1; }
out=$(NOW=1 ZENM_DB=$DB ZPG_TEMPLATE=$TPL timeout 300 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPL"* ]] \
  && ok "an existing template another run has claimed: run.sh refuses" || bad "claimed existing template (rc $rc): $(echo "$out" | head -3)"
[ "$(dboid "$TPL")" = "$TOID" ] && [ -z "$(dboid "$DB")" ] \
  && ok "and builds nothing: the template keeps its OID, no database is made" || bad "the template is $(dboid "$TPL") (was $TOID), $DB is '$(dboid "$DB")'"
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null; HOLD_PID=""

# 2. a build that makes the database and the template, then fails: the last step of tests/lib/build_live.sh (the copy of
#    the template into the database) runs, and its psql then reports a failure, as a dropped connection would
REAL_PSQL=$(command -v psql)
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
"$REAL_PSQL" "\$@"; rc=\$?
if [[ "\$*" == *"create database \\"$DB2\\" template $TPL2"* ]]; then echo "psql: error: connection lost (simulated by tests/export_no_model/claim_test.sh)" >&2; exit 2; fi
exit \$rc
WRAPEOF
chmod +x "$WRAP/psql"
out=$(NOW=1 ZENM_DB=$DB2 ZPG_TEMPLATE=$TPL2 PATH="$WRAP:$PATH" timeout 600 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"FAIL build"* ]] && ok "a build that fails after making both: the run fails" || bad "failed build (rc $rc): $(echo "$out" | tail -3)"
[[ "$out" != *"no recorded OID"* ]] && [ -z "$(dboid "$DB2")" ] && [ -z "$(dboid "$TPL2")" ] \
  && ok "and leaves neither the database nor the template it made" \
  || bad "left behind: $DB2 '$(dboid "$DB2")', $TPL2 '$(dboid "$TPL2")': $(echo "$out" | grep -m2 cleanup)"

# 3. a database the run made but could not drop fails the run (as on #291): the drop of the run's database (renamed to
#    its tombstone name for the drop, tests/lib/name_claim.sh) reports a failure and runs nothing; the run must exit
#    non-zero, say "FAIL cleanup" and never "ALL PASSED"; the tombstone left is this test's to drop
DB3=zenm_cl_c_$ZSFX; TPL3=zenm_cl_tplc_$ZSFX; NAMES3=("$DB3" "$TPL3")
for n in "${NAMES3[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
cleanup3() { local n; for n in "${NAMES3[@]}" $("${PQ[@]}" -c "select datname from pg_database where datname like '${DB3}_zd%'"); do [ -n "$(dboid "$n")" ] || continue
  "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2; done; }
trap 'cleanup; cleanup3' EXIT
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *'drop database "${DB3}_zd'* ]]; then echo "psql: error: connection lost (simulated by tests/export_no_model/claim_test.sh)" >&2; exit 2; fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(NOW=1 ZENM_DB=$DB3 ZPG_TEMPLATE=$TPL3 PATH="$WRAP:$PATH" timeout 900 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: $DB3 (OID "*"could not be dropped"* ]] && [[ "$out" != *"ALL PASSED"* ]] \
  && ok "a database the run made but could not drop: the run fails (rc $rc)" || bad "a failed drop (rc $rc): $(echo "$out" | grep -E 'cleanup|passed,|ALL PASSED' | head -3)"
[ -z "$(dboid "$TPL3")" ] && ok "and the template it made is still dropped" || bad "the template $TPL3 was left behind"

# 4. a database replaced under the run's name in the window between the cleanup's OID check and its drop (CodeAnt on
#    #283, run.sh:75): the drop is one step (tests/lib/name_claim.sh renames the database to a tombstone in the
#    transaction that checks its OID), so the replacement is found there, kept, and the run fails. The wrapper stands in
#    for something that ignores the claims: right before the cleanup's rename transaction, it drops the run's database
#    and makes another under the same name (once).
DB4=zenm_cl_d_$ZSFX; TPL4=zenm_cl_tpld_$ZSFX; DB5=zenm_cl_e_$ZSFX; TPL5=zenm_cl_tple_$ZSFX; DB6=zenm_cl_f_$ZSFX; TPL6=zenm_cl_tplf_$ZSFX
NAMES4=("$DB4" "$TPL4" "$DB5" "$TPL5" "$DB6" "$TPL6")
for n in "${NAMES4[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
cleanup4() { local n; for n in "${NAMES4[@]}"; do [ -n "$(dboid "$n")" ] || continue
  "${PQ[@]}" -c "comment on database \"$n\" is null" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2; done; }
trap 'cleanup; cleanup3; cleanup4' EXIT
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *"rename to"* && "\$*" == *"'$DB4'"* ]] && [ ! -e "$WRAP/replaced_oid" ]; then
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres -c 'drop database "$DB4" with (force)' -c 'create database "$DB4"' > /dev/null || exit 3
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '$DB4'" > "$WRAP/replaced_oid"
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(NOW=1 ZENM_DB=$DB4 ZPG_TEMPLATE=$TPL4 PATH="$WRAP:$PATH" timeout 900 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
ROID=$(cat "$WRAP/replaced_oid" 2> /dev/null)
[ -n "$ROID" ] && [ $rc != 0 ] && [[ "$out" == *"$DB4 is not the database this run made"* ]] && [[ "$out" != *"ALL PASSED"* ]] \
  && ok "a database replaced under the run's name between the cleanup's OID check and its drop: it is kept and the run fails (rc $rc)" \
  || bad "replaced database (replaced '$ROID', rc $rc): $(echo "$out" | grep -E 'cleanup|passed,|ALL PASSED|FAIL' | head -3)"
[ -n "$ROID" ] && [ "$(dboid "$DB4")" = "$ROID" ] && ok "and the replacement is still there, the same database (OID $ROID)" || bad "the replacement $DB4 is '$(dboid "$DB4")' (was '$ROID')"
[ -z "$(dboid "$TPL4")" ] && ok "and the template it made is still dropped" || bad "the template $TPL4 was left behind"

# 5. the same window for a run that claims names first (every test harness here, and build_live through
#    ZELLA_NAME_CLAIMED): the run still holds its claim on the name at the cleanup's rename for the drop, so such a run
#    cannot take the name there. The wrapper stands in for it at that moment: it asks for the claim on the name and
#    replaces the database only if it gets it.
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *"rename to"* && "\$*" == *"'$DB5'"* ]] && [ ! -e "$WRAP/window_claim" ]; then
  got=\$("$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$DB5', 0))")
  echo "\$got" > "$WRAP/window_claim"
  if [ "\$got" = t ]; then "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c 'drop database "$DB5" with (force)' -c 'create database "$DB5"' > /dev/null; fi
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(NOW=1 ZENM_DB=$DB5 ZPG_TEMPLATE=$TPL5 PATH="$WRAP:$PATH" timeout 900 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
WC=$(cat "$WRAP/window_claim" 2> /dev/null)
[ "$WC" = f ] && [ $rc = 0 ] && [[ "$out" == *"ALL PASSED"* ]] && [ -z "$(dboid "$DB5")" ] && [ -z "$(dboid "$TPL5")" ] \
  && ok "at the drop the run still holds the claim on its name: no other run can replace it there; the run passes and drops what it made" \
  || bad "the claim at the DROP is '$WC' (t = not held), rc $rc, left '$(dboid "$DB5")' '$(dboid "$TPL5")': $(echo "$out" | grep -E 'cleanup|passed,|FAIL' | head -3)"

# 6. a template passed in ZPG_TEMPLATE that already exists but is stale (its build fingerprint, the comment
#    tests/lib/build_live.sh writes, is not the current inputs'): build_live would drop and rebuild it, so run.sh refuses
#    it before any build and leaves it exactly as it was (CodeAnt nitpick on #285, the same harness)
rm -f "$WRAP/psql"
"${PQ[@]}" -c "create database \"$TPL6\"" -c "comment on database \"$TPL6\" is '000000000000'" > /dev/null || { echo "FAIL could not make $TPL6"; exit 1; }
T6=$(dboid "$TPL6")
out=$(NOW=1 ZENM_DB=$DB6 ZPG_TEMPLATE=$TPL6 timeout 900 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: the template $TPL6 is stale"* ]] && ok "a stale passed-in template: run.sh refuses" || bad "stale template (rc $rc): $(echo "$out" | head -2)"
[ "$(dboid "$TPL6")" = "$T6" ] && [ "$("${PQ[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$TPL6'")" = 000000000000 ] && [ -z "$(dboid "$DB6")" ] \
  && ok "and leaves it exactly as it was (same OID, same fingerprint), making nothing" || bad "the template is '$(dboid "$TPL6")' (was $T6), $DB6 is '$(dboid "$DB6")'"

# 7. KEEP=1 keeps the run's databases for debugging (CodeAnt nitpick on #283: run.sh's drop before the summary ignored
#    it and dropped them anyway): the run passes and both the database and the template it made are still there
DB7=zenm_cl_g_$ZSFX; TPL7=zenm_cl_tplg_$ZSFX; NAMES7=("$DB7" "$TPL7")
for n in "${NAMES7[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
cleanup7() { local n; for n in "${NAMES7[@]}"; do [ -n "$(dboid "$n")" ] || continue
  "${PQ[@]}" -c "comment on database \"$n\" is null" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2; done; }
trap 'cleanup; cleanup3; cleanup4; cleanup7' EXIT
out=$(KEEP=1 NOW=1 ZENM_DB=$DB7 ZPG_TEMPLATE=$TPL7 timeout 900 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc = 0 ] && [[ "$out" == *"ALL PASSED"* ]] && [ -n "$(dboid "$DB7")" ] && [ -n "$(dboid "$TPL7")" ] \
  && ok "KEEP=1: the run passes and keeps its database and template" || bad "KEEP=1 (rc $rc): $DB7 '$(dboid "$DB7")', $TPL7 '$(dboid "$TPL7")': $(echo "$out" | grep -E 'KEEP|cleanup|passed,' | head -3)"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
