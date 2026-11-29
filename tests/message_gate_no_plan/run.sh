#!/usr/bin/env bash
# sql/zella_message_gate_no_plan.sql on an ISOLATED copy of the production state (never production): the migrations
# production has, up to sql/zella_usage_enforcement.sql (applied 15 Nov 2026) and sql/zella_caller_verification.sql's
# versions of the two prepare functions, then this change applied twice. A
# business with no paid plan or trial: while the messages switch is off nothing changes (the gate only reports it would
# block); with it on, its texts and emails to customers (reminders too) are refused with the reason no_active_plan. A
# business within its allowance is untouched and one over it still gets allowance_used. Unknown versions (body or
# settings) are refused and change nothing; the rollback (run twice) restores every function and grant exactly.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zmsgnoplan
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
# the production state (the list tests/billing/run.sh builds, then what was applied after it)
LIVE=(zella_platform_roles_fix zella_booking_buffers zella_channel_review zella_escalation_rules zella_knowledge_live zella_order_lookup_v2 zella_config_migration
  zella_report_schedules zella_knowledge_learning zella_assistant_delivery zella_plan_languages
  zella_holiday_availability zella_delivery_evidence zella_arrival_windows zella_tables zella_relationships zella_scheduling zella_slots_resource_blocks zella_record_workflows
  zella_batch1_security zella_batch3_pagination zella_brand_name zella_rollback_security zella_n8n_webhook_auth zella_record_files_purge_retry zella_replace_business_hours
  zella_order_lookup_reservations zella_review_sql_fixes zella_seating_handoff zella_billing_allowances zella_platform_emails zella_usage_enforcement zella_business_moments)
"$REPO/tests/lib/build_full.sh" $DB "$REPO/tests/channel/fixture.sql" $(for m in "${LIVE[@]}"; do echo "$REPO/sql/$m.sql"; done) || exit 1
# production also has sql/zella_caller_verification.sql's versions of zella_prepare_sms and zella_prepare_email (read only
# check, 29 Nov 2026: their definitions' md5 are that file's 038dad2c... and d0d67a38...). The file needs much more of
# production than this copy has, so its two definitions are loaded here, and checked to be exactly those versions.
for fn in zella_prepare_sms zella_prepare_email; do
  awk -v fn="$fn" '$0 ~ "^CREATE OR REPLACE FUNCTION public\\." fn "\\(" {on=1} on {print} on && /^end \$function\$;/ {exit}' "$REPO/sql/zella_caller_verification.sql"
done | "${P[@]}" -d $DB > /dev/null || { echo "FAIL loading production's prepare functions"; exit 1; }
[ "$("${P[@]}" -d $DB -c "select string_agg(md5(pg_get_functiondef(f)), ',' order by f::text) from unnest(array['public.zella_prepare_email(uuid,uuid,text,jsonb,text)'::regprocedure, 'public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure]) f")" = "d0d67a384b0e6a3e270e613ca4af923c,038dad2c92525376fbeaf5e4964766a0" ] \
  || { echo "FAIL the prepare functions are not production's versions"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d $DB -c "$1"; }
FWD="$REPO/sql/zella_message_gate_no_plan.sql"; RB="$REPO/sql/rollback/zella_message_gate_no_plan_rollback.sql"
GATE="'public.zella_message_gate(uuid,text,text)'::regprocedure"; SMS="'public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure"
FNS="select md5(string_agg(md5(pg_get_functiondef(f)), ',' order by f::text)) from unnest(array[$GATE, $SMS, 'public.zella_prepare_email(uuid,uuid,text,jsonb,text)'::regprocedure]) f"
STATE="select md5(string_agg(x, ',' order by x)) from (
  select 'f:' || p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'
  union all select 'g:' || p.oid::regprocedure::text || ':' || coalesce(array_to_string(p.proacl, ' '), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public') s"
before=$(q "$STATE"); before_fns=$(q "$FNS")

# refuses a version it does not know (a changed body, or a changed setting with the body untouched), changing nothing
refused() {  # $1 = file, $2 = what, $3 = statement that changes one function, $4 = text the refusal names
  q "create schema zs; create table zs.saved as select f::text n, pg_get_functiondef(f) d from unnest(array[$GATE, $SMS]) f" > /dev/null
  q "$3" > /dev/null; local was; was=$(q "$FNS")
  out=$("${P[@]}" -d $DB -f "$1" 2>&1) && bad "$2 ran over an unknown version" \
    || { echo "$out" | grep -q "$4" && ok "$2 refuses an unknown version ($4)" || bad "$2 refused for another reason: $(echo "$out" | grep -m1 ERROR)"; }
  [ "$(q "$FNS")" = "$was" ] && ok "that refused $2 changed nothing" || bad "that refused $2 changed a function"
  q "do \$\$ declare r record; begin for r in select d from zs.saved loop execute r.d; end loop; end \$\$; drop schema zs cascade" > /dev/null
}
refused "$FWD" apply "do \$\$ begin execute replace(pg_get_functiondef($GATE), 'reminder|resched', 'reminder'); end \$\$" 'is not the tested version'
refused "$FWD" apply "alter function public.zella_prepare_sms(uuid,uuid,text,jsonb,text) set search_path = public, pg_temp" 'other settings'
[ "$(q "$FNS")" = "$before_fns" ] && ok "test setup: the production versions are back" || bad "could not restore the production versions"

for i in 1 2; do out=$("${P[@]}" -d $DB -f "$FWD" 2>&1) || { bad "apply (run $i): $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; exit 1; }; done
ok "applies twice (guarded)"
[ "$(q "select bool_and(position('zella_message_gate_no_plan' in pg_get_functiondef(f)) > 0) from unnest(array[$GATE, $SMS, 'public.zella_prepare_email(uuid,uuid,text,jsonb,text)'::regprocedure]) f")" = t ] && ok "the three functions are changed" || bad "not changed"
[ "$(q "select bool_or(has_function_privilege(r, $GATE, 'execute') or has_function_privilege(r, $SMS, 'execute')) from unnest(array['anon','authenticated']) r")" = f ] \
  && ok "still server only" || bad "callable from the browser"

# behaviour (in a transaction that is rolled back, so the stand ins below leave nothing behind)
out=$("${P[@]}" -d $DB 2>&1 <<'SQL'
begin;
insert into businesses (id, name, phone) values ('b0000000-0000-4000-8000-0000000000f1', 'Test No Plan', '(555) 010-2040'),
                                                ('b0000000-0000-4000-8000-0000000000f2', 'Test Plan', '(555) 010-2041');
do $$ declare g jsonb; r jsonb; begin
  -- no subscription, so no paid plan or trial: the real billing lookups say so
  g := public.zella_message_gate('b0000000-0000-4000-8000-0000000000f1', 'sms', 'lead_acknowledgement');
  assert (g ->> 'would_block')::boolean and g ->> 'reason' = 'no_active_plan' and (g ->> 'allow')::boolean, 'switch off: ' || g;
  -- switch OFF: prepared as before (the unknown customer is the next check, so it answers unknown_customer)
  r := public.zella_prepare_sms('b0000000-0000-4000-8000-0000000000f1', gen_random_uuid(), 'lead_acknowledgement');
  assert r ->> 'reason' = 'unknown_customer', 'switch off blocked a text: ' || r;
  -- switch ON: texts and emails to customers stop, reminders too, and say why
  update platform_settings set value = '{"calls": false, "messages": true}' where key = 'usage_enforcement';
  r := public.zella_prepare_sms('b0000000-0000-4000-8000-0000000000f1', gen_random_uuid(), 'lead_acknowledgement');
  assert not (r ->> 'allowed')::boolean and r ->> 'reason' = 'no_active_plan', 'text with no plan: ' || r;
  r := public.zella_prepare_sms('b0000000-0000-4000-8000-0000000000f1', gen_random_uuid(), 'appointment_reminder');
  assert not (r ->> 'allowed')::boolean and r ->> 'reason' = 'no_active_plan', 'reminder with no plan: ' || r;
  r := public.zella_prepare_email('b0000000-0000-4000-8000-0000000000f1', gen_random_uuid(), 'no_show_follow_up');
  assert not (r ->> 'allowed')::boolean and r ->> 'reason' = 'no_active_plan', 'email with no plan: ' || r;
  raise notice 'PASS a business with no paid plan or trial: while the switch is off nothing changes (the gate reports it would block); with it on, its texts, reminders and emails to customers stop with the reason no_active_plan';
end $$;
-- stand in for the allowance lookup, so each state can be set directly (its own logic is tested in tests/billing)
create table test_state (business_id uuid primary key, st text);
insert into test_state values ('b0000000-0000-4000-8000-0000000000f1', 'no_plan'), ('b0000000-0000-4000-8000-0000000000f2', 'within');
create or replace function public.zella_message_allowance(p_business_id uuid, p_channel text, p_kind text) returns jsonb language sql stable as
  $f$ select case st when 'no_plan' then jsonb_build_object('would_permit', null, 'enforced', false, 'reason', 'no_plan')
                     when 'within' then jsonb_build_object('would_permit', true, 'reason', 'within_allowance')
                     else jsonb_build_object('would_permit', false, 'reason', 'allowance_used') end from test_state where business_id = p_business_id $f$;
do $$ declare r jsonb; begin
  -- a current period with no plan for it is no paid plan either
  r := public.zella_prepare_sms('b0000000-0000-4000-8000-0000000000f1', gen_random_uuid(), 'lead_acknowledgement');
  assert r ->> 'reason' = 'no_active_plan', 'no plan for the period: ' || r;
  -- within its allowance: untouched
  r := public.zella_prepare_sms('b0000000-0000-4000-8000-0000000000f2', gen_random_uuid(), 'lead_acknowledgement');
  assert r ->> 'reason' = 'unknown_customer', 'a business within its allowance was blocked: ' || r;
  -- over it: still allowance_used, as before
  update test_state set st = 'used' where business_id = 'b0000000-0000-4000-8000-0000000000f2';
  r := public.zella_prepare_sms('b0000000-0000-4000-8000-0000000000f2', gen_random_uuid(), 'lead_acknowledgement');
  assert r ->> 'reason' = 'allowance_used', 'over the allowance: ' || r;
  r := public.zella_prepare_email('b0000000-0000-4000-8000-0000000000f2', gen_random_uuid(), 'no_show_follow_up');
  assert r ->> 'reason' = 'allowance_used', 'email over the allowance: ' || r;
  raise notice 'PASS no plan for the current period stops messages too; a business within its allowance is untouched; one over it still gets allowance_used';
end $$;
rollback;
SQL
) && echo "$out" | grep -o 'PASS .*' || bad "behaviour: $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"

# the rollback refuses a changed version too, then restores everything exactly
refused "$RB" rollback "do \$\$ begin execute replace(pg_get_functiondef($GATE), 'reminder|resched', 'reminder'); end \$\$" 'is not the tested version'
for i in 1 2; do out=$("${P[@]}" -d $DB -f "$RB" 2>&1) || { bad "rollback (run $i): $(echo "$out" | grep -m2 ERROR)"; break; }; done
[ "$(q "$FNS")" = "$before_fns" ] && ok "rollback (run twice) restores the three functions exactly" || bad "rollback differs"
[ "$(q "$STATE")" = "$before" ] && ok "rollback leaves every function and grant as before" || bad "functions or grants differ after rollback"
out=$("${P[@]}" -d $DB -f "$FWD" 2>&1) && ok "applies again after the rollback" || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"

echo; [ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
