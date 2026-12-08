#!/usr/bin/env bash
# tests/lib/name_claim.sh and the claim check of tests/lib/build_live.sh (#740; CodeAnt on e831938a and the copies in
# other pull requests). Each case runs a small script that uses the library the way a suite does, then checks what is
# left on the isolated server. Checks:
#   1. the claim session's psql dies: build_live.sh, given the names in ZELLA_NAME_CLAIMED, refuses (the session no
#      longer holds them in pg_locks) and makes nothing;
#   2. a build that fails right after making the template (the copy from it fails: since #288 the template is built
#      under a swap name and has its own name only once it is complete), in a script that exits at once (as
#      tests/lib/aiphone_fixtures.sh does) and whose claim session is gone by cleanup: the template's OID was recorded
#      as soon as build_live.sh gave it its name, so cleanup drops it;
#  2b. a failed restore of the template (under its swap name, #288): nothing is left, under the template's name or the
#      swap name;
#   3. a template passed in that already exists and is stale (its build fingerprint isn't the current inputs'): the run
#      refuses before any build and build_live.sh refuses to rebuild it, and it keeps its OID and fingerprint; a passed
#      in template that is current is used as it is and kept, also when its comment records the run that built it
#      ("<stamp> owner=<run id> oid=<oid>", tests/lib/isolated_guard.sh's zella_template_owner_record, #288);
#   4. a drop whose follow-up lookup fails is never read as "dropped": the run fails;
#   5. the claim session's psql exits and Bash unsets ZCLAIM_LK_PID (and ZCLAIM_LK): under set -u the check and the
#      cleanup still run, report the lost session, fail the run and drop what has a recorded OID (#686);
#   6. just before cleanup drops the run's database, another process (one that ignores claims) drops it and makes a new
#      one under the same name: the new one is kept (the OID check and the drop are one step: a rename to a tombstone
#      name, checked by OID in one transaction, then a drop of the tombstone only; #681's pattern), and the run fails;
#   7. a session still connected to the run's database ("being accessed by other users") doesn't stop its drop;
#   8. the run made and recorded its template, then its claim session died, and another live run claimed that
#      template (it is current, so that run uses it): this run's cleanup keeps it and fails (the tenant review on #740);
#  8b. the same, with the other run connected to that database: its sessions are never ended by this run's cleanup
#      (sessions are ended only once the claim is confirmed as this run's; the tenant review of fabcdf5f, its case 1b);
#   9. the run's claim session died before it built anything, and another run claimed the name and made it: this run's
#      zclaim_record records nothing (the other run's OID is never taken as this run's), and cleanup keeps it;
#  10. a claim session matched by process ID only: build_live.sh also matches its run-unique application_name, so a
#      reused process ID that holds the name for another session is refused.
# Isolated server only (QA-1); made-up names unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; N=zncl_$ZSFX
NAMES=("${N}_a" "${N}_b" "${N}_c" "${N}_f" "${N}_ta" "${N}_tb" "${N}_tc" "${N}_td" "${N}_te")
. "$REPO/tests/lib/isolated_guard.sh"
for n in "${NAMES[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
REAL_PSQL=$(command -v psql)
PQ=("$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
fpr() { "${PQ[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "${NAMES[@]}"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
W=$(mktemp -d)
clear() { local n; for n in "${NAMES[@]}" $("${PQ[@]}" -c "select datname from pg_database where datname like '${N}\_%\_zd%'"); do   # what a case left under this run's names, so one case never sets up the next
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "comment on database \"$n\" is null" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done
  # the swap databases a template build under this run's names may have left (zb<md5 of the name, 8>_[no]<run id>, #288)
  for n in "${NAMES[@]}"; do for s in $("${PQ[@]}" -c "select datname from pg_database where datname like 'zb$(printf '%s' "$n" | md5sum | cut -c1-8)\_%'"); do
    "${PQ[@]}" -c "alter database \"$s\" is_template false" -c "drop database \"$s\" with (force)" > /dev/null || echo "cleanup: could not drop $s" >&2
  done; done; }
HOLDER=zholder_$ZSFX   # the application_name of the sessions that stand in for another run
unhold() { "${PQ[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$HOLDER'" > /dev/null 2>&1
  local i; for i in $(seq 1 100); do [ "$("${PQ[@]}" -c "select count(*) from pg_stat_activity where application_name = '$HOLDER'")" = 0 ] && return 0; sleep 0.1; done; }
trap 'unhold; clear; rm -rf "$W"' EXIT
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
# build_live.sh runs the psql of pg_config --bindir (#288): a pg_config on PATH names the stand-in's directory
mkdir -p "$W/rf"; cat > "$W/rf/psql" <<EOF
#!/usr/bin/env bash
if [[ "\$*" == *"create database \\"${N}_b\\" template ${N}_tb"* ]]; then echo "psql: error: copy failed (simulated by name_claim_test.sh)" >&2; exit 3; fi
exec "$REAL_PSQL" "\$@"
EOF
printf '#!/usr/bin/env bash\n[ "$1" = --bindir ] && { echo %q; exit 0; }\nexit 1\n' "$W/rf" > "$W/rf/pg_config"
chmod +x "$W/rf/psql" "$W/rf/pg_config"
out=$(lib "zclaim_init ${N}_b ${N}_tb
PATH=\"$W/rf:\$PATH\" ZPG_TEMPLATE=${N}_tb \"$REPO/tests/lib/build_live.sh\" ${N}_b || {
  \"$REAL_PSQL\" -X -h \"\$ZPG_HOST\" -p \"\$ZPG_PORT\" -U postgres -qtAX -d postgres -c \"select pg_terminate_backend(\$ZCLAIM_BACKEND)\" > /dev/null
  sleep 0.5; exit 1; }")
[[ "$out" == *"copy failed"* && "$out" == *"rc=1"* ]] && [ -z "$(dboid "${N}_tb")$(dboid "${N}_b")" ] \
  && ok "2. a build that fails right after making the template: its OID was recorded at once, so cleanup drops it (claim session gone, script exited at once)" \
  || bad "2. template left: '$(dboid "${N}_tb")'; $(echo "$out" | grep -m3 -E 'cleanup|copy|rc=')"

clear
# 2b. the template's restore fails (restore.sh runs psql from PATH, here on the swap name zb<md5 of the name>_n<run id>)
SW="zb$(printf '%s' "${N}_tb" | md5sum | cut -c1-8)_n"
mkdir -p "$W/rs"; cat > "$W/rs/psql" <<EOF
#!/usr/bin/env bash
if [[ " \$* " == *" -d ${SW}"* && " \$* " == *" -f - "* ]]; then cat > /dev/null; echo "psql: error: restore failed (simulated by name_claim_test.sh)" >&2; exit 3; fi
exec "$REAL_PSQL" "\$@"
EOF
chmod +x "$W/rs/psql"
out=$(lib "zclaim_init ${N}_c ${N}_tb
PATH=\"$W/rs:\$PATH\" ZPG_TEMPLATE=${N}_tb \"$REPO/tests/lib/build_live.sh\" ${N}_c || exit 1")
left=$("${PQ[@]}" -c "select datname from pg_database where datname like '${SW}%'")
[[ "$out" == *"restore failed"* && "$out" == *"rc=1"* ]] && [ -z "$(dboid "${N}_tb")$(dboid "${N}_c")$left" ] \
  && ok "2b. a failed restore of the template (under its swap name) leaves nothing: no template, no swap database" \
  || bad "2b. failed restore: template '$(dboid "${N}_tb")', swap '$left'; $(echo "$out" | grep -m3 -E 'cleanup|restore|rc=')"

clear
# 3. a stale template passed in: refused before any build, and build_live.sh never rebuilds it
"${PQ[@]}" -c "create database ${N}_tc" -c "comment on database ${N}_tc is '000000000000'" > /dev/null || bad "3. could not make ${N}_tc"
TOID=$(dboid "${N}_tc")
out=$(lib "zclaim_init ${N}_a ${N}_tc
echo INIT_PASSED; ZCLAIM_STATUS=0")
[[ "$out" == *"REFUSED: the template ${N}_tc is stale"* && "$out" != *INIT_PASSED* ]] && [ "$(dboid "${N}_tc")" = "$TOID" ] && [ "$(fpr "${N}_tc")" = 000000000000 ] \
  && ok "3. a stale template passed in: the run refuses before any build; the template keeps its OID and fingerprint" \
  || bad "3. stale template, run: $(echo "$out" | grep -m3 -E 'REFUSED|INIT|rc=')"
# a target of its own (${N}_f): each case that builds directly uses its own name (tests/lib/helpers_test.sh)
out=$(ZELLA_NAME_KEEP_TEMPLATE=${N}_tc ZPG_TEMPLATE=${N}_tc timeout 900 bash "$REPO/tests/lib/build_live.sh" ${N}_f 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"${N}_tc is stale"* ]] && [ "$(dboid "${N}_tc")" = "$TOID" ] && [ "$(fpr "${N}_tc")" = 000000000000 ] && [ -z "$(dboid "${N}_f")" ] \
  && ok "3. build_live.sh refuses to rebuild a stale template the run must keep (ZELLA_NAME_KEEP_TEMPLATE), making nothing" \
  || bad "3. build_live with a kept stale template (rc $rc): $(echo "$out" | head -2); template $(dboid "${N}_tc") (was $TOID), '$(fpr "${N}_tc")'"
clear
# a current template passed in: used as it is, the run's database copied from it, the template kept
ZPG_BUILD_TEMPLATE=1 ZPG_TEMPLATE=${N}_td timeout 900 bash "$REPO/tests/lib/build_live.sh" ${N}_td > /dev/null 2>&1 || bad "3. could not build the template ${N}_td"
DOID=$(dboid "${N}_td"); DFP=$(fpr "${N}_td")
out=$(lib "zclaim_init ${N}_a ${N}_td
zclaim_build && [ -n \"\$ZCLAIM_DB_OID\" ] && echo BUILT_FROM_KEPT
ZCLAIM_STATUS=0")
[[ "$out" == *BUILT_FROM_KEPT* && "$out" == *"rc=0"* ]] && [ "$(dboid "${N}_td")" = "$DOID" ] && [ "$(fpr "${N}_td")" = "$DFP" ] && [ -z "$(dboid "${N}_a")" ] \
  && ok "3. a current template passed in is used as it is and kept (same OID, same fingerprint); the run's database is dropped" \
  || bad "3. current template: $(echo "$out" | grep -m3 -E 'FAIL|REFUSED|BUILT|rc='); template $(dboid "${N}_td") (was $DOID)"
# the same template, its comment now also recording the run that built it (#288): still current, used and kept
( . "$REPO/tests/lib/isolated_guard.sh"; zella_template_owner_record "$ZPG_HOST" "$ZPG_PORT" ${N}_td zrun_$ZSFX ) || bad "3. could not record the owner of ${N}_td"
DFP=$(fpr "${N}_td")
out=$(lib "zclaim_init ${N}_a ${N}_td
zclaim_build && [ -n \"\$ZCLAIM_DB_OID\" ] && echo BUILT_FROM_KEPT
ZCLAIM_STATUS=0")
[[ "$DFP" == *" owner=zrun_$ZSFX oid=$DOID" && "$out" == *BUILT_FROM_KEPT* && "$out" == *"rc=0"* ]] && [ "$(dboid "${N}_td")" = "$DOID" ] && [ "$(fpr "${N}_td")" = "$DFP" ] && [ -z "$(dboid "${N}_a")" ] \
  && ok "3. a current template whose comment records the run that built it (#288) is used as it is and kept, never read as stale" \
  || bad "3. current template with an owner record ('$DFP'): $(echo "$out" | grep -m3 -E 'FAIL|REFUSED|BUILT|rc='); template $(dboid "${N}_td") (was $DOID)"

clear
# 4. the lookup after a drop fails: never read as "dropped"
mkdir -p "$W/df"; cat > "$W/df/psql" <<EOF
#!/usr/bin/env bash
if [[ "\$*" == *"drop database \"${N}_a"* ]]; then touch "$W/dropped"; fi
if [ -e "$W/dropped" ] && { [[ "\$*" == *"select oid from pg_database where datname = '${N}_a'"* ]] || [[ "\$*" == *"from pg_database where oid ="* ]]; }; then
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

clear
# 6. the database is dropped and made again under the run's name just before cleanup drops it
mkdir -p "$W/sw"; cat > "$W/sw/psql" <<PSQLEOF
#!/usr/bin/env bash
if [ ! -e "$W/swapped" ] && [[ "\$*" == *"${N}_b"* ]] && [[ "\$*" == *"drop database"* || "\$*" == *"rename to"* ]]; then
  touch "$W/swapped"
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c 'drop database "${N}_b" with (force)' -c 'create database "${N}_b"' > /dev/null
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '${N}_b'" > "$W/other_oid"
fi
exec "$REAL_PSQL" "\$@"
PSQLEOF
chmod +x "$W/sw/psql"
out=$(PATH="$W/sw:$PATH" lib "zclaim_init ${N}_b ${N}_te
zclaim_psql -c 'create database ${N}_b' > /dev/null && zclaim_record
ZCLAIM_STATUS=0")
other=$(cat "$W/other_oid" 2> /dev/null)
[ -e "$W/swapped" ] && [ -n "$other" ] && [ "$(dboid "${N}_b")" = "$other" ] && [[ "$out" == *"is not the database this run made"* && "$out" != *"rc=0"* ]] \
  && ok "6. a database made again under the run's name just before its drop is kept (OID $other), and the run fails" \
  || bad "6. swap before the drop: made again as '$other', now '$(dboid "${N}_b")'; $(echo "$out" | grep -m3 -E 'FAIL|cleanup|rc=')"
clear
# 7. a session still connected to the run's database
out=$(lib "zclaim_init ${N}_b ${N}_te
zclaim_psql -c 'create database ${N}_b' > /dev/null && zclaim_record
( \"$REAL_PSQL\" -X -h \"\$ZPG_HOST\" -p \"\$ZPG_PORT\" -U postgres -qtAX -d ${N}_b -c 'select pg_sleep(60)' > /dev/null 2>&1 & )
for i in \$(seq 1 50); do [ \"\$(zclaim_psql -c \"select count(*) from pg_stat_activity where datname = '${N}_b'\")\" = 1 ] && { echo CONNECTED; break; }; sleep 0.1; done
ZCLAIM_STATUS=0")
[[ "$out" == *CONNECTED* && "$out" == *"rc=0"* ]] && [ -z "$(dboid "${N}_b")" ] && [ -z "$("${PQ[@]}" -c "select datname from pg_database where datname like '${N}\_%\_zd%'")" ] \
  && ok "7. a session still connected to the run's database doesn't stop its drop; nothing is left, no tombstone either" \
  || bad "7. connected session: $(echo "$out" | grep -m3 -E 'CONNECTED|FAIL|cleanup|rc='); left '$(dboid "${N}_b")'"
clear
# the claim session of the script ends; it waits until its server process is gone (the claims with it)
DIE='B=$ZCLAIM_BACKEND; kill "$ZCLAIM_LK_PID"; wait "$ZCLAIM_LK_PID" 2> /dev/null
for i in $(seq 1 100); do [ "$(zclaim_psql -c "select count(*) from pg_stat_activity where pid = $B")" = 0 ] && break; sleep 0.1; done'
# another run: a session that claims $1 (and with $2 = make, makes it), then stays; the script waits for it
other() { printf '%s\n' "( PGAPPNAME=$HOLDER \"$REAL_PSQL\" -X -h \"\$ZPG_HOST\" -p \"\$ZPG_PORT\" -U postgres -qtAX -d postgres -v ON_ERROR_STOP=1 -c \"select pg_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0))\" $([ "${2:-}" = make ] && echo "-c 'create database $1'") -c 'select pg_sleep(120)' > /dev/null 2>&1 & )
for i in \$(seq 1 100); do [ \"\$(zclaim_psql -c \"select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where l.locktype = 'advisory' and l.granted and a.application_name = '$HOLDER'\")\" = 1 ] $([ "${2:-}" = make ] && echo '&& [ -n "$(zclaim_oid '"$1"')" ]') && { echo OTHER_RUN_HOLDS_IT; break; }; sleep 0.1; done"; }
# 8. this run made and recorded its template, its claim session died, another run claimed the template
out=$(lib "zclaim_init ${N}_a ${N}_tb
zclaim_psql -c 'create database ${N}_tb' > /dev/null && zclaim_record
$DIE
$(other "${N}_tb")
ZCLAIM_STATUS=0")
TBO=$(dboid "${N}_tb")
[[ "$out" == *OTHER_RUN_HOLDS_IT* && "$out" == *"is claimed by another run now"* && "$out" != *"rc=0"* ]] && [ -n "$TBO" ] \
  && ok "8. a template this run made and recorded, claimed by another run after this run's claim session died: kept, and the run fails" \
  || bad "8. dead session, template claimed by another run: '${N}_tb' is '$TBO'; $(echo "$out" | grep -m3 -E 'OTHER|FAIL|cleanup|rc=')"
unhold; clear
# 8b. as 8, and the other run has a session in that database: the cleanup never ends it
out=$(lib "zclaim_init ${N}_a ${N}_tb
zclaim_psql -c 'create database ${N}_tb' > /dev/null && zclaim_record
$DIE
$(other "${N}_tb")
( PGAPPNAME=$HOLDER \"$REAL_PSQL\" -X -h \"\$ZPG_HOST\" -p \"\$ZPG_PORT\" -U postgres -qtAX -d ${N}_tb -c 'select pg_sleep(120)' > /dev/null 2>&1 & )
for i in \$(seq 1 100); do [ \"\$(zclaim_psql -c \"select count(*) from pg_stat_activity where datname = '${N}_tb' and application_name = '$HOLDER'\")\" = 1 ] && { echo OTHER_RUN_CONNECTED; break; }; sleep 0.1; done
ZCLAIM_STATUS=0")
TBO=$(dboid "${N}_tb"); SESS=$("${PQ[@]}" -c "select count(*) from pg_stat_activity where datname = '${N}_tb' and application_name = '$HOLDER'")
[[ "$out" == *OTHER_RUN_HOLDS_IT* && "$out" == *OTHER_RUN_CONNECTED* && "$out" == *"is claimed by another run now"* && "$out" != *"rc=0"* ]] && [ -n "$TBO" ] && [ "$SESS" = 1 ] \
  && ok "8b. the other run's session in the database it claimed is not ended by this run's cleanup, and the database is kept" \
  || bad "8b. other run's session: '$SESS' left of 1, '${N}_tb' is '$TBO'; $(echo "$out" | grep -m3 -E 'OTHER|FAIL|cleanup|rc=')"
unhold; clear
# 9. this run's claim session died before any build; another run claimed the name and made it
out=$(lib "zclaim_init ${N}_b ${N}_te
$DIE
$(other "${N}_b" make)
zclaim_record
echo \"RECORD: [\$(cat \"\$ZCLAIM_OIDS\")]\"
ZCLAIM_STATUS=0")
BO=$(dboid "${N}_b")
[[ "$out" == *OTHER_RUN_HOLDS_IT* && "$out" == *"RECORD: []"* && "$out" != *"rc=0"* ]] && [ -n "$BO" ] \
  && ok "9. after this run's claim session died, another run's database under the name is never recorded as this run's, and it is kept" \
  || bad "9. dead session, name made by another run: '${N}_b' is '$BO'; $(echo "$out" | grep -m3 -E 'OTHER|RECORD|FAIL|cleanup|rc=')"
unhold; clear
# 10. a session with the claim session's process ID but not its application_name (a reused process ID): refused
coproc OTHER10 { PGAPPNAME=$HOLDER exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '${N}_a', 0)), pg_backend_pid();" >&"${OTHER10[1]}"
got=""; read -r -t 30 got <&"${OTHER10[0]}"
out=$(ZELLA_NAME_CLAIMED="${N}_a" ZELLA_NAME_CLAIM_PID=${got#t|} ZELLA_NAME_CLAIM_APP=zclaim_1_2_3_4 ZPG_TEMPLATE=${N}_ta timeout 300 bash "$REPO/tests/lib/build_live.sh" ${N}_a --until zz_no_such_file_$ZSFX 2>&1); rc=$?
[[ "$got" == t\|* ]] && [ $rc != 0 ] && [[ "$out" == *"is not held by a live session"* ]] && [ -z "$(dboid "${N}_a")" ] \
  && ok "10. the claim session's process ID with another application_name (a reused process ID) is refused by build_live.sh, making nothing" \
  || bad "10. process ID only (rc $rc, held '$got'): $(echo "$out" | head -2)"
kill "${OTHER10_PID:-}" 2> /dev/null; unhold

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
