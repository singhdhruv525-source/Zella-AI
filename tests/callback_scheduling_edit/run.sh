#!/usr/bin/env bash
# sql/zella_callback_scheduling_edit.sql on an isolated copy of production's schema before it (never production): the test fails
# without the file and passes with it (applied twice); the rollback (twice) restores both functions and their grants
# and production's structure exactly; both files refuse a function that drifted (VERSION_MISMATCH); the file applies
# again after the rollback. The role and business cases are tests/security/callback_scheduling_test.sql.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_callback_edit_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
# the state just before this file: production now while it is not in sql/MANIFEST, and the state before it once it
# is listed there after rollout, so the before, apply and rollback checks keep testing the change
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_callback_scheduling_edit
GATE=zgate_$$   # the race's gate session (below): ended on exit too, before this run's own database is dropped
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '"'"'$GATE'"'"' and datname = '"'"'$DB'"'"'" > /dev/null 2>&1
      psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_callback_scheduling_edit.sql"; RB="$REPO/sql/rollback/zella_callback_scheduling_edit_rollback.sql"
T="$REPO/tests/security/callback_scheduling_test.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
fns() {
  "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text)
    from pg_proc where oid in ('public.zella_staff_create_callback(uuid,text,text,timestamptz,uuid,text)'::regprocedure,
                               'public.zella_call_schedule_callback(uuid,timestamptz,text,text)'::regprocedure)"
}
CS="'public.zella_call_schedule_callback(uuid,timestamptz,text,text)'::regprocedure"
# drift: someone changed the function's body since (one extra statement); restore: put the saved definition back
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($CS), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($CS)"; }

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration (a viewer's callback goes through)"
before=$(fp); before_fns=$(fns)
"${P[@]}" -f "$F" > /dev/null; after_fns=$(fns); "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] && [ "$after_fns" != "$before_fns" ] || { echo "FAIL the first apply changed nothing or a second apply changed the functions"; exit 1; }
"${P[@]}" -f "$T" | grep -o 'PASS .*'
rollback > /dev/null; rollback > /dev/null
[ "$(fns)" = "$before_fns" ] || { echo "FAIL the rollback did not restore both functions and their grants exactly"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores both functions, their grants and production's structure exactly"
def=$(saved); drift
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$F" > /dev/null; def=$(saved); drift
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS the migration and the rollback both refuse a function that drifted (VERSION_MISMATCH)"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
echo "PASS applies again after the rollback"

# ---- one schema change at a time: both files take the project's schema change lock before their version check
LOCK="hashtextextended('zella_schema_change', 0)"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
done
echo "PASS the migration and the rollback take the schema change lock"
KEY=$("${P[@]}" -c "select $LOCK")
# waits up to 10 s for <n> sessions <granted / not granted> the schema change lock in this database; fails otherwise
waitlocks() { local k=0; until [ "$("${P[@]}" -c "select count(*) from pg_locks l join pg_database d on d.oid = l.database
  where l.locktype = 'advisory' and d.datname = '$DB' and ((l.classid::bigint << 32) | l.objid::bigint) = $KEY and $2")" -ge "$1" ]; do
  k=$((k + 1)); [ $k -gt 50 ] && return 1; sleep 0.2; done; }
# race <holder sql> <first command> [<second command>]: a gate session takes a gate lock and keeps it until it is ended
# (no time limit of its own); once the gate lock is seen granted to that session, a holder takes the schema change
# lock, runs its sql and waits for the gate. The commands start in turn. Once all are seen waiting (or after the 10 s
# timeout, which leaves QUEUED=no) the observer ends the gate session, which must still be holding the gate, so the
# holder commits. Sets RC, E1 and QUEUED.
GATE_SQL="select pg_advisory_lock(hashtextextended('$GATE', 0)); do \$\$ begin loop perform pg_sleep(1); end loop; end \$\$;"
gate_held() {   # the gate lock is granted to the gate session itself
  "${P[@]}" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
    where a.application_name = '$GATE' and a.datname = '$DB' and l.locktype = 'advisory' and l.granted
      and ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('$GATE', 0)"
}
race() {
  local o1 o2 g h p1 p2="" r1=0 r2=0 n=1 k=0 ended=no; o1=$(mktemp); o2=$(mktemp); QUEUED=no
  PGAPPNAME=$GATE "${P[@]}" -c "$GATE_SQL" > /dev/null 2>&1 & g=$!
  until [ "$(gate_held)" = 1 ]; do
    k=$((k + 1)); [ $k -gt 50 ] && { echo "FAIL the gate session did not take its lock"; exit 1; }; sleep 0.2; done
  "${P[@]}" -c "begin; select pg_advisory_xact_lock($LOCK); $1 select pg_advisory_xact_lock(hashtextextended('$GATE', 0)); commit;" > /dev/null & h=$!
  waitlocks 1 granted || { echo "FAIL the holding session did not take the lock"; exit 1; }
  eval "$2" > "$o1" 2>&1 & p1=$!
  if waitlocks 1 "not granted"; then
    if [ -n "${3:-}" ]; then eval "$3" > "$o2" 2>&1 & p2=$!; n=2; fi
    waitlocks "$n" "not granted" && QUEUED=yes
  fi
  [ "$(gate_held)" = 1 ] && ended=yes
  "${P[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$GATE' and datname = '$DB'" > /dev/null
  wait $g || true
  wait $h; wait $p1 || r1=$?; if [ -n "$p2" ]; then wait $p2 || r2=$?; fi
  E1=$(sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' "$o1" | head -1); rm -f "$o1" "$o2"; RC="$r1 $r2"
  [ "$ended" = yes ] || { echo "FAIL the gate was not still holding its lock when the observer released it"; exit 1; }
}
rollback > /dev/null; [ "$(fns)" = "$before_fns" ]
def=$(saved)
# a privileged edit of the function, holding the lock, while the migration starts: it waits, then sees the edit
race "do \$\$ begin execute regexp_replace(pg_get_functiondef($CS), 'begin', 'begin perform 1;'); end \$\$;" '"${P[@]}" -f "$F"'
[ "$QUEUED" = yes ] && [ "${RC% *}" != 0 ] && [ "$E1" = VERSION_MISMATCH ] \
  || { echo "FAIL a schema edit in flight: queued $QUEUED, rc $RC, error $E1"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null; [ "$(fns)" = "$before_fns" ]
echo "PASS a function edit holding the lock: the migration waited, then saw it and refused (VERSION_MISMATCH), changing nothing"
# the migration and its rollback overlapping: both wait, run one after the other, and end where they started
race "" '"${P[@]}" -f "$F"' 'rollback'
[ "$QUEUED" = yes ] && [ "$RC" = "0 0" ] && [ "$(fns)" = "$before_fns" ] \
  || { echo "FAIL apply and rollback overlapping: queued $QUEUED, rc $RC"; exit 1; }
echo "PASS the migration and the rollback overlapping: both waited, ran in turn, and the functions are back exactly"

# both run only at read committed, so a statement after the lock sees what the session before it committed
for f in "$F" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then echo "FAIL $(basename "$f") ran at repeatable read"; exit 1; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL $(basename "$f") at repeatable read: $out"; exit 1; }
done
[ "$(fns)" = "$before_fns" ] || { echo "FAIL a refused run changed something"; exit 1; }
echo "PASS the migration and the rollback refuse to run unless the transaction is read committed (ISOLATION_REQUIRED)"
