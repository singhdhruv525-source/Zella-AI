#!/usr/bin/env bash
# sql/zella_billing_retry_escalation.sql on an ISOLATED copy of the production state (never production): the billing
# migration as production has it (sql/zella_billing_allowances.sql, applied 14 Nov 2026), then this patch applied twice;
# the billing checks (tests/billing/test.sql) run with their no-billing-period case (14b) replaced by
# tests/billing_retry/no_period.sql, so every other billing check, including the retry that does charge, runs on the
# patched function; the rollback (run twice) restores the function exactly; a second apply works.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zbillretry
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
# the same production state tests/billing/run.sh builds
LIVE=(zella_platform_roles_fix zella_booking_buffers zella_channel_review zella_escalation_rules zella_knowledge_live zella_order_lookup_v2 zella_config_migration
  zella_report_schedules zella_knowledge_learning zella_assistant_delivery zella_plan_languages
  zella_holiday_availability zella_delivery_evidence zella_arrival_windows zella_tables zella_relationships zella_scheduling zella_slots_resource_blocks zella_record_workflows
  zella_batch1_security zella_batch3_pagination zella_brand_name zella_rollback_security zella_n8n_webhook_auth zella_record_files_purge_retry zella_replace_business_hours
  zella_order_lookup_reservations zella_review_sql_fixes zella_seating_handoff zella_billing_allowances)
"$REPO/tests/lib/build_full.sh" $DB "$REPO/tests/channel/fixture.sql" $(for m in "${LIVE[@]}"; do echo "$REPO/sql/$m.sql"; done) || exit 1
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d $DB -c "$1"; }
FN="'public.zella_billing_retry_charges(integer)'::regprocedure"
STATE="select md5(string_agg(x, ',' order by x)) from (
  select 'f:' || p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'
  union all select 'g:' || p.oid::regprocedure::text || ':' || coalesce(array_to_string(p.proacl, ' '), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public') s"
before=$(q "$STATE"); before_fn=$(q "select md5(pg_get_functiondef($FN))")
grants_before=$(q "select coalesce(array_to_string(proacl, ' '), '') from pg_proc where oid = $FN")

# refuses on a function it does not know, changing nothing
q "create schema if not exists zt; create table zt.saved as select pg_get_functiondef($FN) d" > /dev/null
q "do \$\$ begin execute replace((select d from zt.saved), 'i.attempts < 4', 'i.attempts < 9'); end \$\$" > /dev/null
out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) && bad "applied over an unknown version" \
  || { echo "$out" | grep -q VERSION_MISMATCH && ok "refuses on a version it does not patch" || bad "refused for another reason: $(echo "$out" | grep -m1 ERROR)"; }
q "do \$\$ begin execute (select d from zt.saved); end \$\$; drop schema zt cascade" > /dev/null
[ "$(q "select md5(pg_get_functiondef($FN))")" = "$before_fn" ] && ok "the refused apply changed nothing" || bad "the refused apply changed the function"

for i in 1 2; do out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) || { bad "apply (run $i): $(echo "$out" | grep -m2 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; exit 1; }; done
ok "applies twice (guarded)"
[ "$(q "select position('zella_billing_retry_escalation' in pg_get_functiondef($FN)) > 0")" = t ] && ok "the retry function is patched" || bad "not patched"
[ "$(q "select coalesce(array_to_string(proacl, ' '), '') from pg_proc where oid = $FN")" = "$grants_before" ] && ok "who may run it is unchanged" || bad "grants changed"
[ "$(q "select bool_or(has_function_privilege(r, $FN, 'execute')) from unnest(array['anon','authenticated']) r")" = f ] \
  && ok "still server only" || bad "callable from the browser"

# the billing checks, with 14b replaced by the new expectations
T="$(mktemp)"; trap 'rm -f "$T"' EXIT
awk -v repl="$HERE/no_period.sql" '
  /^-- 14b\./ { skip = 1; while ((getline l < repl) > 0) print l; next }
  skip && /^end \$\$;/ { skip = 0; next }
  !skip { print }' "$REPO/tests/billing/test.sql" > "$T"
grep -q 'never resolved: after 5 tries it is escalated' "$T" && ! grep -q 'then closes it as no billing period' "$T" && ok "14b replaced in the billing checks" || bad "14b not replaced"
out=$("${P[@]}" -d $DB -f "$T" 2>&1); code=$?
echo "$out" | grep -o 'PASS .*'
[ $code -ne 0 ] && bad "billing checks: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT|DETAIL' | tr '\n' ' ')" || ok "all billing checks pass on the patched function"

for i in 1 2; do out=$("${P[@]}" -d $DB -f "$REPO/sql/rollback/zella_billing_retry_escalation_rollback.sql" 2>&1) || { bad "rollback (run $i): $(echo "$out" | grep -m2 ERROR)"; break; }; done
[ "$(q "select md5(pg_get_functiondef($FN))")" = "$before_fn" ] && ok "rollback (run twice) restores the function exactly" || bad "rollback differs"
[ "$(q "$STATE")" = "$before" ] && ok "rollback leaves every function and grant as before" || bad "functions or grants differ after rollback"
out=$("${P[@]}" -d $DB -f "$REPO/sql/zella_billing_retry_escalation.sql" 2>&1) && ok "applies again after the rollback" || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"

echo; [ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
