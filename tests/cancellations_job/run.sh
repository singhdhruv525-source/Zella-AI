#!/usr/bin/env bash
# sql/zella_cancellations_job.sql on an ISOLATED copy of production's database (tests/lib/build_live.sh). Never
# production. Test data only. Checks: applies, and applies again; the scheduled job exists, created switched off, and
# runs one batch; a batch cancels at most its limit, oldest cancel_at first, each fully (receptionist, automations,
# subscription, audit row); a business not yet due is untouched; the page open path still cancels; only the server may
# run it; drift refused both ways; the rollback (twice) restores the function exactly and removes the job; applies again.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names, claimed for the whole run; only what this run made is dropped, by its OID (tests/lib/name_claim.sh;
# a fixed name let a second run's build drop the first run's database mid-test, CodeAnt on #773)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_canjob_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_canjob_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
# applied 9 Dec (sql/MANIFEST): the state just before it
zclaim_build --until zella_cancellations_job > /dev/null || { zclaim_fail "build_live.sh $DB"; ZCLAIM_STATUS=1; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; ZCLAIM_STATUS=1; exit 1; }
# a build --until an applied file makes no template, so there is none to record
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { echo "FAIL the template's OID was not recorded (or its lookup failed)"; ZCLAIM_STATUS=1; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_cancellations_job.sql"; RB="$REPO/sql/rollback/zella_cancellations_job_rollback.sql"
fp() { q "select md5(pg_get_functiondef('public.zella_process_cancellations()'::regprocedure))"; }
batch() { q "select to_regprocedure('public.zella_cancel_due_batch(integer)') is not null"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_cancellations_due'), 'none')"; }
before=$(fp)

"${P[@]}" -f "$F" > /dev/null && [ "$(batch)" = t ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; ZCLAIM_STATUS=1; exit 1; }
"${P[@]}" -f "$F" > /dev/null && [ "$(q "select count(*) from cron.job where jobname = 'zella_cancellations_due'")" = 1 ] && ok "applies again (one job)" || bad "second apply"
[ "$(job)" = "false|*/15 * * * *|select public.zella_cancel_due_batch(200)" ] && ok "the job runs every 15 minutes, one batch of 200, created switched off" || bad "job: $(job)"

OWNER=f5000000-0000-0000-0000-000000000001
q "insert into auth.users (id, email, email_confirmed_at) values ('$OWNER', 'owner@cancel-job.test', now())" > /dev/null
mk() { # name, cancel_at expression -> id
  local b; b=$(q "insert into public.businesses (name, industry_id, is_active, cancel_at, cancel_requested_at) select '$1', id, true, $2, now() from public.industries order by slug limit 1 returning id" | head -1)
  q "insert into public.ai_agents (business_id, name, agent_type, status) values ('$b', 'Ava', 'receptionist', 'active');
     insert into public.automations (business_id, name, trigger_type, status) values ('$b', 'Reminders', 'appointment_reminder', 'active');
     insert into public.subscriptions (business_id, status) values ('$b', 'active')" > /dev/null
  echo "$b"
}
state() { q "select (b.cancelled_at is not null) || ',' || b.is_active || ',' || (select string_agg(status, '/') from public.ai_agents where business_id = b.id) || ',' ||
  (select string_agg(status, '/') from public.automations where business_id = b.id) || ',' || (select string_agg(status, '/') from public.subscriptions where business_id = b.id) || ',' ||
  (select count(*) from public.audit_logs where business_id = b.id and action = 'business.cancelled') from public.businesses b where b.id = '$1'"; }
D1=$(mk 'Due 1' "now() - interval '5 days'"); D2=$(mk 'Due 2' "now() - interval '4 days'"); D3=$(mk 'Due 3' "now() - interval '3 days'")
D4=$(mk 'Due 4' "now() - interval '2 days'"); D5=$(mk 'Due 5' "now() - interval '1 hour'"); LATER=$(mk 'Later' "now() + interval '2 days'")
[ "$(q "select public.zella_cancel_due_batch(2)")" = 2 ] && [ "$(state "$D1")" = "true,false,disabled,disabled,cancelled,1" ] && [ "$(state "$D2")" = "true,false,disabled,disabled,cancelled,1" ] \
  && [ "$(state "$D3")" = "false,true,active,active,active,0" ] && ok "a batch of 2 cancels the 2 oldest due, fully and audited, and leaves the rest" || bad "batch: $(state "$D1") $(state "$D3")"
[ "$(q "select public.zella_cancel_due_batch(2)")" = 2 ] && [ "$(q "select public.zella_cancel_due_batch(2)")" = 1 ] && [ "$(q "select public.zella_cancel_due_batch(2)")" = 0 ] && ok "later batches finish the rest, then there is nothing to do" || bad "later batches"
[ "$(state "$D5")" = "true,false,disabled,disabled,cancelled,1" ] && [ "$(state "$LATER")" = "false,true,active,active,active,0" ] && ok "a business not yet due is untouched" || bad "not due: $(state "$LATER")"
[ "$(q "select public.zella_cancel_due_batch(0)")" = 0 ] && [ "$(q "select public.zella_cancel_due_batch(null)")" = 0 ] && ok "a limit under 1 or none does nothing (never unbounded)" || bad "bad limit"
D6=$(mk 'Due 6' "now() - interval '1 minute'")
[ "$(q "select public.zella_process_cancellations()")" = 1 ] && [ "$(state "$D6")" = "true,false,disabled,disabled,cancelled,1" ] && ok "the page open path (no argument) still cancels, in one batch" || bad "page open path"
[ "$(q "select has_function_privilege('authenticated','public.zella_cancel_due_batch(integer)','execute') or has_function_privilege('anon','public.zella_cancel_due_batch(integer)','execute')")" = f ] \
  && [ "$(q "select has_function_privilege('service_role','public.zella_cancel_due_batch(integer)','execute')")" = t ] && ok "only the server may run a batch (SEC-7)" || bad "grants"

# rollback
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$before" ] && [ "$(batch)" = f ] && [ "$(job)" = none ] && ok "rollback restores the function exactly and removes the job" || bad "rollback: $(fp) $(batch) $(job)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$before" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(batch)" = t ] && [ "$(job)" = "false|*/15 * * * *|select public.zella_cancel_due_batch(200)" ] && ok "applies again after the rollback, the job off again" || bad "re-apply"
# the owner's switch survives a re-run: a job switched on stays on
q "select cron.alter_job(jobid, active := true) from cron.job where jobname = 'zella_cancellations_due'" > /dev/null
"${P[@]}" -f "$F" > /dev/null && [ "$(job | cut -d'|' -f1)" = true ] && ok "re-running the file never switches the job off again" || bad "re-run reset the switch"
# drift
q "create or replace function public.zella_cancel_due_batch(p_limit integer) returns integer language sql as \$\$ select 0 \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed batch function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(batch)" = t ] && ok "rollback refuses a changed batch function (ROLLBACK_DRIFT)" || bad "rollback drift"
echo "$fails failed"
ZCLAIM_STATUS=$([ "$fails" = 0 ] && echo 0 || echo 1)
exit "$ZCLAIM_STATUS"
