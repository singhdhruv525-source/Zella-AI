#!/usr/bin/env bash
# The 7 day delivery summary counts every outcome (CodeAnt round 3 on #679), sql/zella_delivery_summary_outcomes.sql.
# Checks: before, closed_usage, over_call_limit, forwarded_payment and closed_payment calls are in no column; refuses
# repeatable read; applies (the four new columns, at the end; every earlier column the same), twice; each business's own
# rows only, the last 7 days only; the grants exactly as before, also with a grant option, another grantee and a default
# privilege that would add one (as on Supabase); rollback exact (definition and grants), twice, archive cleared; drift
# and a missing or changed archive refused both ways, changing nothing.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only (SEC-4).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names, claimed for the whole run; only what this run made is dropped, by its OID (tests/lib/name_claim.sh)
ZSFX="$$_$RANDOM"; DB=${DB:-zdso_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdso_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }
zclaim_check
# a role of this run's own (roles are server wide): made below, dropped at exit, after the run's database is gone
RR="zdso_reader_$ZSFX"
zclaim_on_exit() { psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop role if exists $RR" > /dev/null; }
# zella_delivery_summary_outcomes is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_delivery_summary_outcomes}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop zella_payment_stop_calls
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a build --until an applied file makes no template, so there is none to record
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { echo "FAIL the template's OID was not recorded (or its lookup failed); $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
F="$REPO/sql/zella_delivery_summary_outcomes.sql"; RB="$REPO/sql/rollback/zella_delivery_summary_outcomes_rollback.sql"
SIG="public.zella_admin_agent_deliveries_summary(uuid[])"
OLD=39670a0a9cf1cc2c70d8002f30bd5e98; NEW=ad61819d3985ebf03d1bac3df36ea7a8
md() { q "select md5(pg_get_functiondef('$SIG'::regprocedure))"; }
acl() { q "select string_agg(x.grantee::regrole::text || ':' || x.privilege_type || ':' || x.is_grantable, ',' order by x.grantee::regrole::text, x.privilege_type)
           from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x where p.oid = '$SIG'::regprocedure"; }
arch() { q "select (select count(*) from public.zella_function_archive where migration = 'zella_delivery_summary_outcomes') + (select count(*) from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes')"; }
# the summary as server code reads it (auth.role() is service_role)
sumall() { q "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true) is null, set_config('request.jwt.claim.role', 'service_role', true) is null;
           set local role service_role; select $2 from public.zella_admin_agent_deliveries_summary(array['$1']::uuid[]); commit;" 2>&1; }
sum() { sumall "$@" | grep -v '^$' | tail -1; }
OLDCOLS="served_7d || '/' || not_ready_7d || '/' || unknown_number_7d || '/' || forwarded_usage_7d || '/' || last_outcome"
NEWCOLS="closed_usage_7d || '/' || over_call_limit_7d || '/' || forwarded_payment_7d || '/' || closed_payment_7d"
# A's calls: 2 served, 3 forwarded_usage, 2 closed_usage, 1 over_call_limit, 4 forwarded_payment, 1 closed_payment in
# the last 7 days, and one of each older than that; B: 1 forwarded_payment
q "insert into public.assistant_deliveries (business_id, provider_call_id, outcome, created_at)
   select '$A', 'dso-' || o || '-' || i, o, now() - interval '1 hour' * i
     from (values ('served', 2), ('forwarded_usage', 3), ('closed_usage', 2), ('over_call_limit', 1), ('forwarded_payment', 4), ('closed_payment', 1)) v(o, n),
          generate_series(1, n) i;
   insert into public.assistant_deliveries (business_id, provider_call_id, outcome, created_at)
   select '$A', 'dso-old-' || o, o, now() - interval '8 days'
     from unnest(array['served', 'forwarded_usage', 'closed_usage', 'over_call_limit', 'forwarded_payment', 'closed_payment']) o;
   insert into public.assistant_deliveries (business_id, provider_call_id, outcome) values ('$B', 'dso-b-1', 'forwarded_payment')" > /dev/null || bad "fixture deliveries"
OLDA=$(sum "$A" "$OLDCOLS"); OLDB=$(sum "$B" "$OLDCOLS")
[ "$(md)" = "$OLD" ] && [[ "$OLDA" == 2/0/0/3/* ]] && ok "before: the applied summary counts served and forwarded_usage only (8 of A's 13 calls in no column)" || bad "before: $(md) $OLDA"
[[ "$(sumall "$A" closed_payment_7d)" == *"does not exist"* ]] && ok "before: there is no column for the payment stop's calls (the gap)" || bad "before columns"
ACL0=$(acl)

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md)" = "$OLD" ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
[ "$(md)" = "$NEW" ] && ok "the summary is this file's version ($NEW)" || bad "md5 $(md)"
[ "$(sum "$A" "$NEWCOLS")" = "2/1/4/1" ] && ok "A's closed_usage, over_call_limit, forwarded_payment and closed_payment calls of the last 7 days are counted" || bad "A counts: $(sum "$A" "$NEWCOLS")"
[ "$(sum "$B" "$NEWCOLS")" = "0/0/1/0" ] && ok "each business counts only its own calls" || bad "B counts: $(sum "$B" "$NEWCOLS")"
[ "$(sum "$A" "$OLDCOLS")" = "$OLDA" ] && [ "$(sum "$B" "$OLDCOLS")" = "$OLDB" ] && ok "every earlier column gives what it gave before" || bad "old columns: $(sum "$A" "$OLDCOLS")"
[ "$(q "select string_agg(a, ',' order by n) from unnest((select proargnames from pg_proc where oid = '$SIG'::regprocedure)) with ordinality t(a, n)")" = \
  "p_business_ids,business_id,last_outcome,last_at,served_7d,not_ready_7d,unknown_number_7d,forwarded_usage_7d,last_problems,last_problem_at,served_version,published_version,published_sync_status,published_sync_error,closed_usage_7d,over_call_limit_7d,forwarded_payment_7d,closed_payment_7d" ] \
  && ok "the four new columns come last; every earlier column keeps its place" || bad "columns"
[ "$(acl)" = "$ACL0" ] && ok "the grants are exactly as before" || bad "grants: $(acl) (was $ACL0)"
[ "$(arch)" = 2 ] && ok "the original and its grants are kept for the rollback" || bad "archive $(arch)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)|$(acl)|$(arch)" = "$NEW|$ACL0|2" ] && ok "applies again, changing nothing" || bad "second apply"

"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)|$(acl)|$(arch)" = "$OLD|$ACL0|0" ] && ok "rollback restores the definition and the grants exactly, and clears its archive" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR) $(md) $(acl)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)|$(acl)" = "$OLD|$ACL0" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(sum "$A" "$OLDCOLS")" = "$OLDA" ] && ok "after the rollback the summary answers as before" || bad "after rollback $(sum "$A" "$OLDCOLS")"

# grants that are not the plain ones: a grant option, another grantee, and a default privilege that would give a new
# function to anon (as Supabase's do): the file and the rollback put back exactly what was there
q "do \$\$ begin if not exists (select 1 from pg_roles where rolname = '$RR') then create role $RR nologin; end if; end \$\$;
   grant execute on function $SIG to service_role with grant option; grant execute on function $SIG to $RR;
   alter default privileges in schema public grant execute on functions to anon" > /dev/null || bad "grant fixture"
ACL1=$(acl)
[[ "$ACL1" == *"service_role:EXECUTE:true"* && "$ACL1" == *$RR* && "$ACL1" != *anon* ]] || bad "grant fixture: $ACL1"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)|$(acl)" = "$NEW|$ACL1" ] && ok "with a grant option, another grantee and a default privilege, the grants come back exactly" || bad "apply grants: $(acl)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)|$(acl)" = "$OLD|$ACL1" ] && ok "and the rollback gives them back exactly too" || bad "rollback grants: $(acl)"
q "alter default privileges in schema public revoke execute on functions from anon;
   revoke grant option for execute on function $SIG from service_role; revoke execute on function $SIG from $RR" > /dev/null
[ "$(acl)" = "$ACL0" ] || bad "grants not put back: $(acl)"

# drift: a changed function stops the file; a changed or missing archive stops the rollback; nothing changes
"${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply"
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_delivery_summary_outcomes'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md)|$(acl)|$(arch)" = "$NEW|$ACL0|2" ] && ok "the rollback never runs a changed archived text (ROLLBACK_DRIFT), changing nothing" || bad "rollback over a changed archive"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a re-run refuses a changed archived original" || bad "re-run over a changed archive"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_delivery_summary_outcomes'" > /dev/null
q "create table public.zt_dso as select * from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes';
   delete from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(md)" = "$NEW" ] && ok "the rollback refuses without the recorded grants (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "rollback without grants"
q "insert into public.zella_migration_values select * from public.zt_dso; drop table public.zt_dso" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)|$(acl)|$(arch)" = "$OLD|$ACL0|0" ] && ok "with the archive put back, the rollback restores it exactly" || bad "rollback after repair"
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'begin', 'begin '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(arch)" = 0 ] && ok "a changed function stops the file, changing nothing" || bad "apply drift"
DR=$(md)
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md)" = "$DR" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
