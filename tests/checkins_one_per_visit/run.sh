#!/usr/bin/env bash
# sql/zella_checkins_one_per_visit.sql (D-104) on an isolated copy of production's schema before it (never production):
# the behavior checks fail without the file and pass with it (applied twice); two check-ins for one visit written at
# the same moment leave the second held back (it waits on the first's lock, seen in pg_locks); the apply waits at most 5
# seconds for its lock on followup_tasks; the rollback (twice) restores the five
# functions, their grants and production's structure exactly; both files refuse a function that drifted, and a retry
# trigger that changed (also with the file's function absent); both refuse an archive that isn't production's version
# whole (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE_MISSING, VERSION_MISMATCH); the file refuses check-ins queued before it with no
# visit or beside another for their visit (CHECKINS_QUEUED); both refuse to run outside read committed and take the
# schema change lock; the rollback refuses an archive row under its name for another function; the file applies again
# after the rollback.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (as tests/resend_lock_order/run.sh, #740): run-unique names by default, the database and the template
# build_live keeps (never the shared zlive); a database that already exists is refused, never rebuilt; on exit this run
# drops only what it made, each checked by its OID: the database, and the template only when this run made it (a
# template passed in ZPG_TEMPLATE that already existed is used, never dropped).
ZSFX="$$_$RANDOM"; DB=${ZPG_DB:-zpr_checkins_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpr_checkins_tpl_$ZSFX}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
# $1 a database name: prints its OID, or nothing when there is no such database; fails when the lookup itself failed
# (CodeAnt on #740: an empty answer from a failed query read as "doesn't exist")
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
lookup() {   # $1 a name, $2 the variable to set: its OID or ''; a failed lookup refuses the run, nothing dropped or made
  local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists ($ZPG_HOST port $ZPG_PORT); nothing was dropped or made"; exit 1; }
  printf -v "$2" '%s' "$o"; }
for n in "$DB" "$ZPG_TEMPLATE"; do
  [[ "$n" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: database name $n (lower case letters, digits and _ only)"; exit 1; }
done
[ "$DB" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
# The names are claimed before they are checked, and held for the whole run: a session advisory lock per name, in one
# psql session kept open beside this run. A second run with the same name refuses at once, so two runs can never both
# pass the "doesn't exist" check below and then rebuild, and so drop, each other's database. The session, and with it
# the locks, ends when this run does. Only an explicit "f" from the server means another run holds a name; no answer
# (the session could not be opened, or stopped) is reported as that, with psql's own message.
ZLKERR=$(mktemp)
coproc ZLK { exec "${PQ[@]}" 2> "$ZLKERR"; }
ZLK_PID=$ZLK_PID
trap 'kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"' EXIT   # until the full cleanup below
zlock() {   # $1 a database name: 0 when this run now holds it; 1 when another run does; 2 when the server did not answer
  local got=""
  { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"; } 2> /dev/null
  read -r -t 10 got <&"${ZLK[0]}" 2> /dev/null || true
  case "$got" in t) return 0;; f) return 1;; esac
  echo "REFUSED: could not open the lock session to the test server ($ZPG_HOST port $ZPG_PORT)$(kill -0 "$ZLK_PID" 2> /dev/null || echo '; it has stopped'): $(head -3 "$ZLKERR")"
  return 2; }
claimed() { case $1 in 0) return 0;; 1) echo "REFUSED: another run is using the name $2 (set $3 to a new name)";; esac; exit 1; }
rc=0; zlock "$DB" || rc=$?; claimed $rc "$DB" ZPG_DB
lookup "$DB" have; [ -z "$have" ] || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set ZPG_DB to a new name)"; exit 1; }
TPL_NEW=0
lookup "$ZPG_TEMPLATE" have
if [ -z "$have" ]; then
  rc=0; zlock "$ZPG_TEMPLATE" || rc=$?; claimed $rc "$ZPG_TEMPLATE" ZPG_TEMPLATE
  lookup "$ZPG_TEMPLATE" have; [ -z "$have" ] && TPL_NEW=1
fi
# the names this run holds: build_live refuses a name another run has claimed, never these
export ZELLA_NAME_CLAIMED="$DB$([ "$TPL_NEW" = 1 ] && echo " $ZPG_TEMPLATE")"
OWN_OID=""; TPL_OID=""
zdrop() {   # $1 a database this run made, $2 its OID as made ('' = not recorded: nothing is dropped)
  local o; o=$(dboid "$1") || { echo "cleanup: $1 could not be checked; it is kept" >&2; return 0; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 0; }
  if [ "$o" = "$2" ]; then "${PQ[@]}" -c "drop database \"$1\" with (force)" > /dev/null || echo "cleanup: could not drop $1" >&2
  else echo "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept" >&2; fi
}
cleanup() { zdrop "$DB" "$OWN_OID"; if [ "$TPL_NEW" = 1 ]; then zdrop "$ZPG_TEMPLATE" "$TPL_OID"; fi
  kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; return 0; }
trap cleanup EXIT
# right after build_live made the database (and the template, when this run made it), as the fixtures' hook does (a
# failed lookup records nothing, so nothing is dropped; the checks below then fail the run)
zella_after_build() { OWN_OID=$(dboid "$DB") || OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then TPL_OID=$(dboid "$ZPG_TEMPLATE") || TPL_OID=""; fi; return 0; }
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_checkins_one_per_visit || { echo "FAIL build"; exit 1; }
zella_after_build
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (CodeAnt nitpick on #740)
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_checkins_one_per_visit.sql"; RB="$REPO/sql/rollback/zella_checkins_one_per_visit_rollback.sql"
T="$HERE/behavior.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
SIGS="'public.zella_set_message_policy(uuid,jsonb)'::regprocedure, 'public.zella_message_policy_for(uuid)'::regprocedure, 'public.zella_message_policy_trg()'::regprocedure, 'public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)'::regprocedure, 'public.zella_decide_draft(uuid,boolean,text)'::regprocedure"
fns() { "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text) from pg_proc where oid in ($SIGS)"; }
TRG="'public.zella_message_policy_trg()'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($TRG), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($TRG)"; }

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks passed without the migration"; exit 1; fi
echo "PASS the behavior checks fail without the migration (an owner can still choose a check-in after every visit)"
before=$(fp); before_fns=$(fns)
if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1); then echo "FAIL the file ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = "$before_fns" ] || { echo "FAIL expected ISOLATION_REQUIRED and no change, got: $out"; exit 1; }
# the apply waits at most 5 seconds for its lock on followup_tasks (backend review of #285: appointment triggers write
# it for the AI receptionist's bookings, AI-12): while another session holds a write lock on it, the apply stops with a
# lock timeout well before that session ends, and changes nothing
HOLDAPP="zr_checkin_hold_$ZSFX"
PGAPPNAME=$HOLDAPP "${P[@]}" -c "begin" -c "lock table public.followup_tasks in row exclusive mode" -c "select pg_sleep(60)" -c "commit" > /dev/null 2>&1 &
hold=$!
seen=0
for _ in $(seq 100); do
  [ "$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$HOLDAPP' and wait_event = 'PgSleep'" | tail -1)" = 1 ] && { seen=1; break; }
  sleep 0.1
done
[ "$seen" = 1 ] || { echo "FAIL the session holding followup_tasks never started"; kill "$hold" 2> /dev/null || true; exit 1; }
t0=$(date +%s)
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the file applied while another session held a write lock on followup_tasks"; exit 1; fi
took=$(( $(date +%s) - t0 ))
"${P[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and application_name = '$HOLDAPP'" > /dev/null
wait "$hold" || true
[[ "$out" == *"lock timeout"* ]] && [ "$took" -le 15 ] && [ "$(fns)" = "$before_fns" ] \
  || { echo "FAIL expected a lock timeout within 15 seconds and nothing changed, got ($took s): $out"; exit 1; }
echo "PASS the apply waits at most 5 seconds for its lock on followup_tasks (lock timeout after $took s), changing nothing"
"${P[@]}" -f "$F" > /dev/null; after_fns=$(fns); "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] && [ "$after_fns" != "$before_fns" ] || { echo "FAIL the first apply changed nothing or a second apply changed the functions"; exit 1; }
echo "PASS refuses outside read committed; applies, and a second run changes nothing"
"${P[@]}" -f "$T" | grep -o 'PASS .*'
# two check-ins for one visit written at the same moment by two sessions: the second waits for the first and is held
# back (DB-8: a lock per customer, never a bare check then insert). Its own fake business, removed afterwards.
"${P[@]}" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status)
    values ('c2000000-0000-0000-0000-000000000010', 'Check-ins race', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone)
    values ('c2000000-0000-0000-0000-000000000011', 'c2000000-0000-0000-0000-000000000010', 'Bo', '+15555550102');
  insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status)
    values ('c2000000-0000-0000-0000-000000000012', 'c2000000-0000-0000-0000-000000000010', 'c2000000-0000-0000-0000-000000000011',
            'Visit', now() - interval '2 hours', now() - interval '1 hour', 'completed')" > /dev/null
checkin() { # id, kind
  echo "insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
    values ('$1', 'c2000000-0000-0000-0000-000000000010', 'c2000000-0000-0000-0000-000000000011',
            'c2000000-0000-0000-0000-000000000012', '$2', 'sms', now());"; }
# run-unique application names, every look limited to this run's database, and the activity snapshot cleared before
# each look (each psql call is its own session too), so two runs at once never see each other's sessions. Synchronized
# on the lock itself, never on timing (backend review of #285): session 1 writes its check-in, then commits only once
# pg_locks shows session 2 waiting for a lock it can't get (the customer lock); if that is never seen within 10 seconds
# session 1 stops with RACE_TIMEOUT and the check fails
S1APP="zr_checkin_s1_$ZSFX"; S2APP="zr_checkin_s2_$ZSFX"; S1ERR=$(mktemp)
{ echo "begin;"; checkin c2000000-0000-0000-0000-000000000031 feedback_request
  echo "do \$\$ declare n integer := 0; begin
          loop
            perform pg_stat_clear_snapshot();
            exit when exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                               where a.datname = current_database() and a.application_name = '$S2APP' and not l.granted);
            n := n + 1; if n > 200 then raise exception 'RACE_TIMEOUT: session 2 never waited on a lock'; end if;
            perform pg_sleep(0.05);
          end loop; end \$\$;"
  echo "commit;"; } | PGAPPNAME=$S1APP "${P[@]}" -f - > /dev/null 2> "$S1ERR" &
first=$!
# the second starts only once the first holds the lock: its insert is done and it is sleeping inside its transaction
seen=0
for _ in $(seq 100); do
  [ "$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$S1APP' and wait_event = 'PgSleep'" | tail -1)" = 1 ] && { seen=1; break; }
  sleep 0.1
done
[ "$seen" = 1 ] || { echo "FAIL the first session never reached its sleep"; wait "$first" || true; exit 1; }
checkin c2000000-0000-0000-0000-000000000032 post_appointment_follow_up | PGAPPNAME=$S2APP "${P[@]}" -f - > /dev/null
s1rc=0; wait "$first" || s1rc=$?
s1err=$(cat "$S1ERR"); rm -f "$S1ERR"
[ "$s1rc" = 0 ] || { echo "FAIL session 1 never saw session 2 wait on the lock (pg_locks): $s1err"; exit 1; }
got=$("${P[@]}" -c "select string_agg(kind || '=' || status, ',' order by id) from public.followup_tasks where business_id = 'c2000000-0000-0000-0000-000000000010'
  and kind in ('feedback_request', 'post_appointment_follow_up')")
"${P[@]}" -c "delete from public.followup_tasks where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.appointments where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.customers where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.businesses where id = 'c2000000-0000-0000-0000-000000000010'" > /dev/null
[ "$got" = "feedback_request=pending,post_appointment_follow_up=skipped" ] \
  || { echo "FAIL two check-ins for one visit at the same moment: expected the second held back, got $got"; exit 1; }
echo "PASS two check-ins for one visit at the same moment: the second waits for the first's lock (seen in pg_locks) and is held back"
rollback > /dev/null; rollback > /dev/null
[ "$(fns)" = "$before_fns" ] || { echo "FAIL the rollback did not restore the five functions and their grants exactly"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks still pass after the rollback"; exit 1; fi
echo "PASS rollback twice restores the five functions, their grants and production's structure exactly"
def=$(saved); drift
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$F" > /dev/null; def=$(saved); drift
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] || { echo "FAIL expected ROLLBACK_DRIFT, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) both refuse a function that drifted"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
"${P[@]}" -f "$T" > /dev/null
echo "PASS applies again after the rollback, and the behavior checks pass again"
# the retry trigger itself drifted (CodeAnt P2 on #285): another WHEN, or switched off, with the same function body.
# The migration refuses (VERSION_MISMATCH) and the rollback refuses (ROLLBACK_DRIFT), and neither changes the trigger.
tdef() { "${P[@]}" -c "select coalesce((select pg_get_triggerdef(t.oid) || '|' || t.tgenabled::text from pg_trigger t
  where t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'), 'none')"; }
mine=$(tdef)
for change in "drop trigger zella_checkin_retry on public.followup_tasks; create trigger zella_checkin_retry before update of status on public.followup_tasks for each row when (old.status = 'failed') execute function public.zella_checkin_retry_trg()" \
              "alter table public.followup_tasks disable trigger zella_checkin_retry"; do
  "${P[@]}" -c "$change" > /dev/null; changed=$(tdef)
  if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration replaced a changed retry trigger"; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(tdef)" = "$changed" ] || { echo "FAIL expected VERSION_MISMATCH and the trigger kept, got: $out"; exit 1; }
  if out=$(rollback 2>&1); then echo "FAIL the rollback dropped a changed retry trigger"; exit 1; fi
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(tdef)" = "$changed" ] && [ "$(fns)" = "$after_fns" ] || { echo "FAIL expected ROLLBACK_DRIFT and nothing changed, got: $out"; exit 1; }
  "${P[@]}" -c "drop trigger zella_checkin_retry on public.followup_tasks; create trigger zella_checkin_retry before update of status on public.followup_tasks
    for each row when (old.status = 'failed' and new.status = 'pending') execute function public.zella_checkin_retry_trg()" > /dev/null
  [ "$(tdef)" = "$mine" ] || { echo "FAIL could not put the retry trigger back: $(tdef)"; exit 1; }
done
"${P[@]}" -f "$F" > /dev/null; [ "$(tdef)" = "$mine" ] || { echo "FAIL the file changed its own retry trigger on a second run"; exit 1; }
echo "PASS the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) both refuse a retry trigger that changed, and keep it"
LOCK="hashtextextended('zella_schema_change', 0)"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
done
if out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback 2>&1); then echo "FAIL the rollback ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL expected ISOLATION_REQUIRED from the rollback, got: $out"; exit 1; }
echo "PASS the migration and the rollback take the schema change lock and refuse outside read committed"
# the archive pairing (the rollback hardening, as #291's and #740's): the rollback runs an archived function only when
# its stored md5 and the md5 of its text are both production's; a missing archive row is ROLLBACK_ARCHIVE_MISSING; a
# re-run of the file checks the same pair. Nothing changes.
AW="where migration = 'zella_checkins_one_per_visit' and signature = 'public.zella_decide_draft(uuid,boolean,text)'"
arch() { "${P[@]}" -c "select coalesce(string_agg(signature || ':' || definition_md5 || ':' || md5(definition), ',' order by signature), '-') from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'"; }
arch0=$(arch)
for step in "update public.zella_function_archive set definition_md5 = md5('x') $AW~ROLLBACK_DRIFT~a stored md5 that isn't production's" \
            "update public.zella_function_archive set definition_md5 = '7b92fc3ca810755ab48ffe626cbaf2e2', definition = definition || ' ' $AW~ROLLBACK_DRIFT~an archived text that isn't production's" \
            "delete from public.zella_function_archive $AW~ROLLBACK_ARCHIVE_MISSING~no archive row"; do
  "${P[@]}" -c "create table if not exists public.zr_arch as select * from public.zella_function_archive $AW" > /dev/null
  "${P[@]}" -c "${step%%~*}" > /dev/null; a1=$(arch); want=${step#*~}; want=${want%%~*}
  if out=$(rollback 2>&1); then echo "FAIL the rollback ran with ${step##*~}"; exit 1; fi
  [[ "$out" == *"$want"* ]] && [ "$(fns)" = "$after_fns" ] && [ "$(arch)" = "$a1" ] && [ "$(tdef)" = "$mine" ] || { echo "FAIL expected $want and nothing changed (${step##*~}), got: $out"; exit 1; }
  if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL a re-run passed with ${step##*~}"; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fns)" = "$after_fns" ] && [ "$(arch)" = "$a1" ] || { echo "FAIL expected VERSION_MISMATCH from a re-run (${step##*~}), got: $out"; exit 1; }
  "${P[@]}" -c "delete from public.zella_function_archive $AW; insert into public.zella_function_archive select * from public.zr_arch; drop table public.zr_arch" > /dev/null
  [ "$(arch)" = "$arch0" ] || { echo "FAIL could not put the archive row back: $(arch) / $arch0"; exit 1; }
done
echo "PASS the rollback (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE_MISSING) and a re-run (VERSION_MISMATCH) refuse an archive that isn't production's version whole, and change nothing"
# an archive row under this file's name for another function (backend review of #285): the rollback runs and deletes only
# the five rows it checked, so it refuses (ROLLBACK_DRIFT), runs nothing and keeps that row
"${P[@]}" -c "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  select 'zella_checkins_one_per_visit', 'public.zr_other()', d, md5(d) from (select \$d\$create or replace function public.zr_other() returns int language sql as 'select 1'\$d\$ as d) x" > /dev/null
a1=$(arch)
if out=$(rollback 2>&1); then echo "FAIL the rollback ran with another function's archive row under its name"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = "$after_fns" ] && [ "$(arch)" = "$a1" ] && [ -z "$("${P[@]}" -c "select to_regprocedure('public.zr_other()')")" ] \
  || { echo "FAIL expected ROLLBACK_DRIFT, nothing run and the row kept, got: $out / $(arch)"; exit 1; }
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_checkins_one_per_visit' and signature = 'public.zr_other()'; drop function if exists public.zr_other()" > /dev/null
[ "$(arch)" = "$arch0" ] || { echo "FAIL could not remove the other archive row"; exit 1; }
echo "PASS the rollback refuses an archive row under its name for another function (ROLLBACK_DRIFT): it runs nothing and keeps the row"

# rolled back: a trigger named zella_checkin_retry that isn't this file's, with this file's function absent (CodeAnt P2
# on #285): the migration refuses (VERSION_MISMATCH) and the rollback refuses (ROLLBACK_DRIFT); neither replaces or
# drops it
rollback > /dev/null
[ "$(fns)" = "$before_fns" ] && [ "$(tdef)" = none ] || { echo "FAIL the rollback before the trigger case"; exit 1; }
"${P[@]}" -c "create function public.zr_other_trg() returns trigger language plpgsql as \$f\$ begin return new; end \$f\$;
  create trigger zella_checkin_retry before update of status on public.followup_tasks for each row execute function public.zr_other_trg()" > /dev/null
other=$(tdef)
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration replaced another function's zella_checkin_retry trigger"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(tdef)" = "$other" ] && [ "$(fns)" = "$before_fns" ] || { echo "FAIL expected VERSION_MISMATCH and the trigger kept, got: $out"; exit 1; }
if out=$(rollback 2>&1); then echo "FAIL the rollback dropped another function's zella_checkin_retry trigger"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(tdef)" = "$other" ] || { echo "FAIL expected ROLLBACK_DRIFT and the trigger kept, got: $out"; exit 1; }
"${P[@]}" -c "drop trigger zella_checkin_retry on public.followup_tasks; drop function public.zr_other_trg()" > /dev/null
echo "PASS with this file's function absent, a zella_checkin_retry trigger that isn't this file's stops the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), and is kept"

# check-ins queued before the file (CodeAnt P2 on #285): one pending with no visit (as an industry automation queued
# them before), or pending beside another check-in for its visit, stops the file (CHECKINS_QUEUED), changing nothing;
# with none, it applies; a re-run never waits for one queued after it
"${P[@]}" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status)
    values ('c3000000-0000-0000-0000-000000000010', 'Check-ins queued', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone)
    values ('c3000000-0000-0000-0000-000000000011', 'c3000000-0000-0000-0000-000000000010', 'Gus', '+15555550107');
  insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status)
    values ('c3000000-0000-0000-0000-000000000012', 'c3000000-0000-0000-0000-000000000010', 'c3000000-0000-0000-0000-000000000011',
            'Visit', now() - interval '5 days', now() - interval '5 days' + interval '1 hour', 'completed')" > /dev/null
q3() { "${P[@]}" -c "$1" > /dev/null; }
task3() { # id, appointment or null, kind, vars
  local v='{}'; [ $# -ge 4 ] && v=$4
  q3 "insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at, vars)
      values ('$1', 'c3000000-0000-0000-0000-000000000010', 'c3000000-0000-0000-0000-000000000011', $2, '$3', 'sms', now() + interval '1 day', '$v')"; }
queued() { # what the case leaves pending, then: the file refuses and nothing changes
  if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the file applied with $1"; exit 1; fi
  [[ "$out" == *CHECKINS_QUEUED* ]] && [ "$(fns)" = "$before_fns" ] && [ "$(tdef)" = none ] || { echo "FAIL expected CHECKINS_QUEUED and nothing changed ($1), got: $out"; exit 1; }; }
task3 c3000000-0000-0000-0000-000000000031 null record_status_update '{"record_title": "your visit", "status_line": "Thanks"}'
queued "an industry check-in queued with no visit"
q3 "delete from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010'"
task3 c3000000-0000-0000-0000-000000000032 "'c3000000-0000-0000-0000-000000000012'" feedback_request
q3 "update public.followup_tasks set created_at = now() - interval '4 days' where id = 'c3000000-0000-0000-0000-000000000032'"
task3 c3000000-0000-0000-0000-000000000033 "'c3000000-0000-0000-0000-000000000012'" post_appointment_follow_up
[ "$("${P[@]}" -c "select string_agg(status, ',' order by id) from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010'")" = "pending,pending" ] \
  || { echo "FAIL fixture: the old rule should have let both check-ins for the visit queue (outside its window)"; exit 1; }
queued "two check-ins queued for one visit"
# a review request queued with no visit is not a check-in, and doesn't stop it
q3 "delete from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010'"
task3 c3000000-0000-0000-0000-000000000034 null record_status_update '{"record_title": "your visit", "review": true}'
"${P[@]}" -f "$F" > /dev/null || { echo "FAIL the file refused with only a review request queued"; exit 1; }
[ "$(fns)" = "$after_fns" ] && [ "$(tdef)" = "$mine" ] || { echo "FAIL the file did not apply"; exit 1; }
task3 c3000000-0000-0000-0000-000000000035 null feedback_request
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = "$after_fns" ] || { echo "FAIL a re-run waited for a check-in queued after the file"; exit 1; }
q3 "delete from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010';
    delete from public.appointments where business_id = 'c3000000-0000-0000-0000-000000000010';
    delete from public.customers where business_id = 'c3000000-0000-0000-0000-000000000010';
    delete from public.businesses where id = 'c3000000-0000-0000-0000-000000000010'"
echo "PASS check-ins queued before the file with no visit, or beside another for their visit, stop it (CHECKINS_QUEUED) and nothing changes; with none it applies, and a re-run never waits"
