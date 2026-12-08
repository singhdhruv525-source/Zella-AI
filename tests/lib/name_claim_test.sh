#!/usr/bin/env bash
# tests/lib/name_claim.sh and the claim check of tests/lib/build_live.sh (#740; CodeAnt on e831938a and the copies in
# other pull requests). Each case runs a small script that uses the library the way a suite does, then checks what is
# left on the isolated server. Checks:
#   1. the claim session's psql dies: build_live.sh, given the names in ZELLA_NAME_CLAIMED, refuses (the session no
#      longer holds them in pg_locks) and makes nothing;
#   2. a build that fails right after making the template (a failed restore), in a script that exits at once (as
#      tests/lib/aiphone_fixtures.sh does) and whose claim session is gone by cleanup: the template's OID was recorded
#      as soon as build_live.sh made it, so cleanup drops it;
#   3. a template passed in that already exists and is stale (its build fingerprint isn't the current inputs'): the run
#      refuses before any build and build_live.sh refuses to rebuild it, and it keeps its OID and fingerprint; a passed
#      in template that is current is used as it is and kept;
#   4. a drop whose follow-up lookup fails is never read as "dropped": the run fails;
#   5. the claim session's psql exits and Bash unsets ZCLAIM_LK_PID (and ZCLAIM_LK): under set -u the check and the
#      cleanup still run, report the lost session, fail the run and drop what has a recorded OID (#686).
# Isolated server only (QA-1); made-up names unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; N=zncl_$ZSFX
NAMES=("${N}_a" "${N}_b" "${N}_ta" "${N}_tb" "${N}_tc" "${N}_td" "${N}_te")
. "$REPO/tests/lib/isolated_guard.sh"
for n in "${NAMES[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
REAL_PSQL=$(command -v psql)
PQ=("$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
fpr() { "${PQ[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "${NAMES[@]}"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
W=$(mktemp -d)
clear() { local n; for n in "${NAMES[@]}"; do   # what a case left under this run's names, so one case never sets up the next
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "comment on database \"$n\" is null" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap 'clear; rm -rf "$W"' EXIT
# runs a script body after sourcing the library under set -u, as a suite does; prints its output, then "rc=<status>"
lib() { printf 'set -u\n. %q\n%s\n' "$REPO/tests/lib/name_claim.sh" "$1" > "$W/s.sh"; local out rc
  out=$(timeout 900 bash "$W/s.sh" 2>&1); rc=$?; printf '%s\nrc=%s\n' "$out" "$rc"; }
gone() { local i; for i in $(seq 1 100); do [ "$("${PQ[@]}" -c "select count(*) from pg_stat_activity where pid = $1")" = 0 ] && return 0; sleep 0.1; done; return 1; }

# 1. the claim session's psql dies; build_live.sh is then run with the variables still set
out=$(lib "zclaim_init ${N}_a ${N}_ta
B=\$ZCLAIM_BACKEND; kill \"\$ZCLAIM_LK_PID\"; wait \"\$ZCLAIM_LK_PID\" 2> /dev/null
for i in \$(seq 1 100); do [ \"\$(\"$REAL_PSQL\" -X -h \"\$ZPG_HOST\" -p \"\$ZPG_PORT\" -U postgres -qtAX -d postgres -c \"select count(*) from pg_stat_activity where pid = \$B\")\" = 0 ] && break; sleep 0.1; done
ZPG_TEMPLATE=${N}_ta \"$REPO/tests/lib/build_live.sh\" ${N}_a && echo BUILT
ZCLAIM_STATUS=0")
[[ "$out" == *"is not held by a live session"* && "$out" != *BUILT* ]] && [ -z "$(dboid "${N}_a")$(dboid "${N}_ta")" ] \
  && ok "1. the claim session's psql died: build_live refuses the names in ZELLA_NAME_CLAIMED and makes nothing" \
  || bad "1. dead claim session: $(echo "$out" | grep -m3 -E 'build_live|BUILT|rc=')"

clear
# 2. a build that fails right after making the template; the script exits at once and its claim session is gone first
mkdir -p "$W/rf"; cat > "$W/rf/psql" <<EOF
#!/usr/bin/env bash
if [[ " \$* " == *" -d ${N}_tb "* && " \$* " == *" -f - "* ]]; then cat > /dev/null; echo "psql: error: restore failed (simulated by name_claim_test.sh)" >&2; exit 3; fi
exec "$REAL_PSQL" "\$@"
EOF
chmod +x "$W/rf/psql"
out=$(lib "zclaim_init ${N}_b ${N}_tb
PATH=\"$W/rf:\$PATH\" ZPG_TEMPLATE=${N}_tb \"$REPO/tests/lib/build_live.sh\" ${N}_b || {
  \"$REAL_PSQL\" -X -h \"\$ZPG_HOST\" -p \"\$ZPG_PORT\" -U postgres -qtAX -d postgres -c \"select pg_terminate_backend(\$ZCLAIM_BACKEND)\" > /dev/null
  sleep 0.5; exit 1; }")
[[ "$out" == *"restore failed"* && "$out" == *"rc=1"* ]] && [ -z "$(dboid "${N}_tb")$(dboid "${N}_b")" ] \
  && ok "2. a build that fails right after making the template: its OID was recorded at once, so cleanup drops it (claim session gone, script exited at once)" \
  || bad "2. template left: '$(dboid "${N}_tb")'; $(echo "$out" | grep -m3 -E 'cleanup|restore|rc=')"

clear
# 3. a stale template passed in: refused before any build, and build_live.sh never rebuilds it
"${PQ[@]}" -c "create database ${N}_tc" -c "comment on database ${N}_tc is '000000000000'" > /dev/null || bad "3. could not make ${N}_tc"
TOID=$(dboid "${N}_tc")
out=$(lib "zclaim_init ${N}_a ${N}_tc
echo INIT_PASSED; ZCLAIM_STATUS=0")
[[ "$out" == *"REFUSED: the template ${N}_tc is stale"* && "$out" != *INIT_PASSED* ]] && [ "$(dboid "${N}_tc")" = "$TOID" ] && [ "$(fpr "${N}_tc")" = 000000000000 ] \
  && ok "3. a stale template passed in: the run refuses before any build; the template keeps its OID and fingerprint" \
  || bad "3. stale template, run: $(echo "$out" | grep -m3 -E 'REFUSED|INIT|rc=')"
out=$(ZELLA_NAME_KEEP_TEMPLATE=${N}_tc ZPG_TEMPLATE=${N}_tc timeout 900 bash "$REPO/tests/lib/build_live.sh" ${N}_a 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"${N}_tc is stale"* ]] && [ "$(dboid "${N}_tc")" = "$TOID" ] && [ "$(fpr "${N}_tc")" = 000000000000 ] && [ -z "$(dboid "${N}_a")" ] \
  && ok "3. build_live.sh refuses to rebuild a stale template the run must keep (ZELLA_NAME_KEEP_TEMPLATE), making nothing" \
  || bad "3. build_live with a kept stale template (rc $rc): $(echo "$out" | head -2); template $(dboid "${N}_tc") (was $TOID), '$(fpr "${N}_tc")'"
clear
# a current template passed in: used as it is, the run's database copied from it, the template kept
ZPG_TEMPLATE=${N}_td timeout 900 bash "$REPO/tests/lib/build_live.sh" ${N}_td > /dev/null 2>&1 || bad "3. could not build the template ${N}_td"
DOID=$(dboid "${N}_td"); DFP=$(fpr "${N}_td")
out=$(lib "zclaim_init ${N}_a ${N}_td
zclaim_build && [ -n \"\$ZCLAIM_DB_OID\" ] && echo BUILT_FROM_KEPT
ZCLAIM_STATUS=0")
[[ "$out" == *BUILT_FROM_KEPT* && "$out" == *"rc=0"* ]] && [ "$(dboid "${N}_td")" = "$DOID" ] && [ "$(fpr "${N}_td")" = "$DFP" ] && [ -z "$(dboid "${N}_a")" ] \
  && ok "3. a current template passed in is used as it is and kept (same OID, same fingerprint); the run's database is dropped" \
  || bad "3. current template: $(echo "$out" | grep -m3 -E 'FAIL|REFUSED|BUILT|rc='); template $(dboid "${N}_td") (was $DOID)"

clear
# 4. the lookup after a drop fails: never read as "dropped"
mkdir -p "$W/df"; cat > "$W/df/psql" <<EOF
#!/usr/bin/env bash
if [[ "\$*" == *"drop database \"${N}_a\""* ]]; then touch "$W/dropped"; fi
if [ -e "$W/dropped" ] && [[ "\$*" == *"select oid from pg_database where datname = '${N}_a'"* ]]; then
  echo "psql: error: connection to server failed (simulated by name_claim_test.sh)" >&2; exit 2; fi
exec "$REAL_PSQL" "\$@"
EOF
chmod +x "$W/df/psql"
out=$(PATH="$W/df:$PATH" lib "zclaim_init ${N}_a ${N}_te
zclaim_psql -c 'create database ${N}_a' > /dev/null && zclaim_record
ZCLAIM_STATUS=0")
[ -e "$W/dropped" ] && [[ "$out" == *"could not be checked after the drop"* && "$out" != *"rc=0"* ]] \
  && ok "4. a failed lookup after the drop is not read as dropped: the run fails, naming the database" \
  || bad "4. failed lookup after the drop: $(echo "$out" | grep -m3 -E 'FAIL|cleanup|rc=')"

clear
# 5. the claim session's psql exits and Bash unsets ZCLAIM_LK_PID: set -u never aborts the check or the cleanup
out=$(lib "zclaim_init ${N}_b ${N}_te
zclaim_psql -c 'create database ${N}_b' > /dev/null && zclaim_record
kill \"\$ZCLAIM_LK_PID\"; wait \"\$ZCLAIM_LK_PID\" 2> /dev/null
[ -z \"\${ZCLAIM_LK_PID:-}\" ] && echo REAPED
zclaim_check
echo AFTER_CHECK")
[[ "$out" == *REAPED* && "$out" == *"has ended"* && "$out" != *"unbound variable"* && "$out" != *AFTER_CHECK* && "$out" != *"rc=0"* ]] && [ -z "$(dboid "${N}_b")" ] \
  && ok "5. the claim psql exited and Bash unset ZCLAIM_LK_PID: under set -u the run reports the lost session, fails, and drops its recorded database" \
  || bad "5. coprocess gone under set -u: $(echo "$out" | grep -m4 -E 'unbound|REAPED|ended|FAIL|rc='); ${N}_b '$(dboid "${N}_b")'"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
