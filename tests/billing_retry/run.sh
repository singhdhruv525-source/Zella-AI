#!/usr/bin/env bash
# sql/zella_billing_retry_escalation.sql on an ISOLATED copy of the production state (never production): the billing
# migration as production has it (sql/zella_billing_allowances.sql, applied 14 Nov 2026), then this patch applied twice;
# the billing checks (tests/billing/test.sql) run with their no-billing-period case (14b) replaced by
# tests/billing_retry/no_period.sql, so every other billing check, including the retry that does charge, runs on the
# patched functions; the rollback (run twice) restores both patched functions exactly (every public function and grant as before); a second
# apply works.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_billing_retry_escalation   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zbillretry_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
# the same production state tests/billing/run.sh builds
LIVE=(zella_platform_roles_fix zella_booking_buffers zella_channel_review zella_escalation_rules zella_knowledge_live zella_order_lookup_v2 zella_config_migration
  zella_report_schedules zella_knowledge_learning zella_assistant_delivery zella_plan_languages
  zella_holiday_availability zella_delivery_evidence zella_arrival_windows zella_tables zella_relationships zella_scheduling zella_slots_resource_blocks zella_record_workflows
  zella_batch1_security zella_batch3_pagination zella_brand_name zella_rollback_security zella_n8n_webhook_auth zella_record_files_purge_retry zella_replace_business_hours
  zella_order_lookup_reservations zella_review_sql_fixes zella_seating_handoff zella_billing_allowances)
if zown_now; then "$REPO/tests/lib/build_live.sh" $DB > /dev/null || { echo "FAIL build"; exit 1; }; . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
else
"$REPO/tests/lib/build_full.sh" $DB "$REPO/tests/channel/fixture.sql" $(for m in "${LIVE[@]}"; do echo "$REPO/sql/$m.sql"; done) || exit 1
fi
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d $DB -c "$1"; }
FN="'public.zella_billing_retry_charges(integer)'::regprocedure"
if ! zown_now; then
STATE="select md5(string_agg(x, ',' order by x)) from (
  select 'f:' || p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'
  union all select 'g:' || p.oid::regprocedure::text || ':' || coalesce(array_to_string(p.proacl, ' '), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public') s"
before=$(q "$STATE"); before_fn=$(q "select md5(pg_get_functiondef($FN))")
q "create schema zh; create table zh.orig_open_issue as select pg_get_functiondef('public.zella_usage_open_issue(uuid,uuid,text,text,jsonb)'::regprocedure) d" > /dev/null
grants_before=$(q "select coalesce(array_to_string(proacl, ' '), '') from pg_proc where oid = $FN")

# refuses on a function it does not know, changing nothing
q "create schema if not exists zt; create table zt.saved as select pg_get_functiondef($FN) d" > /dev/null
# a change outside the patched lines (the retry limit) must be refused too: the guard is the whole body's fingerprint
q "do \$\$ begin execute replace((select d from zt.saved), 'least(coalesce(p_limit, 100), 500)', 'least(coalesce(p_limit, 100), 250)'); end \$\$" > /dev/null
altered=$(q "select md5(pg_get_functiondef($FN))")
out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) && bad "applied over an unknown version" \
  || { grep -q VERSION_MISMATCH <<< "$out" && ok "refuses on a version it does not patch (changed outside the patched lines)" || bad "refused for another reason: $(echo "$out" | grep -m1 ERROR)"; }
[ "$(q "select md5(pg_get_functiondef($FN))")" = "$altered" ] && ok "the refused apply changed nothing" || bad "the refused apply changed the function"
q "do \$\$ begin execute (select d from zt.saved); end \$\$" > /dev/null
[ "$(q "select md5(pg_get_functiondef($FN))")" = "$before_fn" ] && ok "test setup: the original function is back" || bad "could not restore the original"
# a change to a setting only, with the body untouched, is refused too: the settings have their own fingerprint. Two
# settings are tried: search_path, and the planner support function (also outside the body)
attr_refused() {  # $1 = file, $2 = what
  local change was
  q "create schema if not exists zs; drop table if exists zs.saved; create table zs.saved as select pg_get_functiondef($FN) d" > /dev/null
  for change in "set search_path = public, pg_temp" "support pg_catalog.generate_series_int4_support"; do
    q "alter function public.zella_billing_retry_charges(integer) $change" > /dev/null
    was=$(q "select md5(pg_get_functiondef($FN))")
    out=$("${P[@]}" -d $DB -f "$1" 2>&1) && bad "$2 ran over a function whose settings changed ($change)" \
      || { grep -q 'other settings' <<< "$out" && ok "$2 refuses a function whose settings changed, body untouched ($change)" || bad "$2 refused for another reason: $(echo "$out" | grep -m1 ERROR)"; }
    [ "$(q "select md5(pg_get_functiondef($FN))")" = "$was" ] && ok "that refused $2 changed nothing" || bad "that refused $2 changed the function"
    q "do \$\$ begin execute (select d from zs.saved); end \$\$" > /dev/null
  done
  q "drop schema zs cascade" > /dev/null
}
attr_refused "$REPO/sql/zella_billing_retry_escalation.sql" apply
[ "$(q "select md5(pg_get_functiondef($FN))")" = "$before_fn" ] && ok "test setup: the original settings are back" || bad "could not restore the original settings"
# the second function (zella_usage_open_issue) is guarded the same way: a version it does not know is refused
OI="'public.zella_usage_open_issue(uuid,uuid,text,text,jsonb)'::regprocedure"
q "create schema zo; create table zo.saved as select pg_get_functiondef($OI) d" > /dev/null
q "do \$\$ begin execute replace((select d from zo.saved), 'interval ''15 minutes''', 'interval ''16 minutes'''); end \$\$" > /dev/null
altered=$(q "select md5(pg_get_functiondef($OI))")
out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) && bad "applied over an unknown zella_usage_open_issue" \
  || { grep -q 'zella_usage_open_issue is not the version' <<< "$out" && ok "refuses an unknown version of zella_usage_open_issue" || bad "refused for another reason: $(echo "$out" | grep -m1 ERROR)"; }
[ "$(q "select md5(pg_get_functiondef($OI))")" = "$altered" ] && [ "$(q "select md5(pg_get_functiondef($FN))")" = "$before_fn" ] \
  && ok "that refused apply changed neither function" || bad "that refused apply changed a function"
q "do \$\$ begin execute (select d from zo.saved); end \$\$; drop schema zo cascade" > /dev/null

for i in 1 2; do out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) || { bad "apply (run $i): $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; exit 1; }; done
ok "applies twice (guarded)"
[ "$(q "select position('zella_billing_retry_escalation' in pg_get_functiondef($FN)) > 0 and position('zella_billing_retry_escalation' in pg_get_functiondef($OI)) > 0")" = t ] && ok "both functions are patched" || bad "not patched"
[ "$(q "select coalesce(array_to_string(proacl, ' '), '') from pg_proc where oid = $FN")" = "$grants_before" ] && ok "who may run it is unchanged" || bad "grants changed"
[ "$(q "select bool_or(has_function_privilege(r, $FN, 'execute')) from unnest(array['anon','authenticated']) r")" = f ] \
  && ok "still server only" || bad "callable from the browser"
fi
# the billing checks, with 14b replaced by the new expectations
# kept next to tests/billing/test.sql: its \ir includes (../../sql/...) resolve from the file's own folder
T="$(mktemp "$REPO/tests/billing/.retry_checks_XXXXXX.sql")"; trap 'rm -f "$T"; "${P[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
awk -v repl="$HERE/no_period.sql" '
  /^-- 14b\./ { skip = 1; while ((getline l < repl) > 0) print l; next }
  skip && /^end \$\$;/ { skip = 0; tail = 1; next }
  tail && /^\\endif/ { tail = 0; next }   # the choice between the two states of tests/billing/test.sql goes with it
  !skip { print }' "$REPO/tests/billing/test.sql" > "$T"
grep -q 'never resolved: after 5 tries it is escalated' "$T" && grep -q 'never ages out' "$T" && ! grep -q 'then closes it as no billing period' "$T" && ok "14b replaced in the billing checks" || bad "14b not replaced"
out=$("${P[@]}" -d $DB -v now=$(zown_now && echo 1 || echo 0) -f "$T" 2>&1); code=$?
echo "$out" | grep -o 'PASS .*'
[ $code -ne 0 ] && bad "billing checks: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT|DETAIL' | tr '\n' ' ')" || ok "all billing checks pass on the patched function"

if ! zown_now; then
# the rollback refuses a patched function that was changed afterwards, and leaves it as it is
q "drop table zt.saved; create table zt.saved as select pg_get_functiondef($FN) d" > /dev/null
q "do \$\$ begin execute replace((select d from zt.saved), 'least(coalesce(p_limit, 100), 500)', 'least(coalesce(p_limit, 100), 250)'); end \$\$" > /dev/null
altered=$(q "select md5(pg_get_functiondef($FN))")
out=$("${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_billing_retry_escalation_rollback.sql" 2>&1) && bad "rollback ran over a function changed after the patch" \
  || { grep -q VERSION_MISMATCH <<< "$out" && ok "rollback refuses a function changed after the patch" || bad "rollback refused for another reason: $(echo "$out" | grep -m1 ERROR)"; }
[ "$(q "select md5(pg_get_functiondef($FN))")" = "$altered" ] && ok "the refused rollback changed nothing" || bad "the refused rollback changed the function"
q "do \$\$ begin execute (select d from zt.saved); end \$\$; drop schema zt cascade" > /dev/null
attr_refused "$REPO/sql/rollback/zella_billing_retry_escalation_rollback.sql" rollback
for i in 1 2; do out=$("${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_billing_retry_escalation_rollback.sql" 2>&1) || { bad "rollback (run $i): $(echo "$out" | grep -m2 ERROR)"; break; }; done
[ "$(q "select md5(pg_get_functiondef($FN))")" = "$before_fn" ] && ok "rollback (run twice) restores the retry function exactly" || bad "rollback differs"
[ "$(q "$STATE")" = "$before" ] && ok "rollback leaves every function and grant as before" || bad "functions or grants differ after rollback"
out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) && ok "applies again after the rollback" || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"

# half applied (only one of the two functions patched): the rollback refuses and changes nothing; the apply completes it
q "do \$\$ begin execute (select d from zh.orig_open_issue); end \$\$" > /dev/null
was=$(q "$STATE")
out=$("${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_billing_retry_escalation_rollback.sql" 2>&1) && bad "rollback ran over a half applied patch" \
  || { grep -q 'only one of' <<< "$out" && ok "rollback refuses a half applied patch" || bad "rollback refused for another reason: $(echo "$out" | grep -m1 ERROR)"; }
[ "$(q "$STATE")" = "$was" ] && ok "that refused rollback changed nothing" || bad "that refused rollback changed a function"
out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) \
  && [ "$(q "select position('zella_billing_retry_escalation' in pg_get_functiondef('public.zella_usage_open_issue(uuid,uuid,text,text,jsonb)'::regprocedure)) > 0")" = t ] \
  && ok "the apply completes a half applied patch" || bad "apply over a half applied patch: $(echo "$out" | grep -m1 ERROR)"
q "drop schema zh cascade" > /dev/null

fi
echo; [ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
