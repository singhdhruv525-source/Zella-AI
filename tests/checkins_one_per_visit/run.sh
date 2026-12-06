#!/usr/bin/env bash
# sql/zella_checkins_one_per_visit.sql (D-104) on an isolated copy of production's schema before it (never production):
# the behavior checks fail without the file and pass with it (applied twice); two check-ins for one visit written at
# the same moment leave the second held back; the rollback (twice) restores the four
# functions, their grants and production's structure exactly; both files refuse a function that drifted; both refuse
# to run outside read committed and take the schema change lock; the file applies again after the rollback.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZPG_DB:-zpr_checkins_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
# the cleanup is set before the build, so a build that fails after creating the database still drops it
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_checkins_one_per_visit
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
{ echo "begin;"; checkin c2000000-0000-0000-0000-000000000031 feedback_request; echo "select pg_sleep(2); commit;"; } | "${P[@]}" -f - > /dev/null &
first=$!
# the second starts only once the first holds the lock: its insert is done and it is sleeping inside its transaction
for _ in $(seq 100); do
  [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = '$DB' and state = 'active' and query like '%pg_sleep(2)%' and pid <> pg_backend_pid()")" = 1 ] && break
  sleep 0.1
done
checkin c2000000-0000-0000-0000-000000000032 post_appointment_follow_up | "${P[@]}" -f - > /dev/null
wait "$first"
got=$("${P[@]}" -c "select string_agg(kind || '=' || status, ',' order by id) from public.followup_tasks where business_id = 'c2000000-0000-0000-0000-000000000010'
  and kind in ('feedback_request', 'post_appointment_follow_up')")
"${P[@]}" -c "delete from public.followup_tasks where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.appointments where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.customers where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.businesses where id = 'c2000000-0000-0000-0000-000000000010'" > /dev/null
[ "$got" = "feedback_request=pending,post_appointment_follow_up=skipped" ] \
  || { echo "FAIL two check-ins for one visit at the same moment: expected the second held back, got $got"; exit 1; }
echo "PASS two check-ins for one visit at the same moment: the second waits for the first and is held back"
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
