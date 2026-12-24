#!/usr/bin/env bash
# sql/zella_mfa_policy_gap.sql on an ISOLATED copy of the production schema (tests/lib/build_live.sh), never production.
# Test people and businesses only. Exits 1 on any failure.
# Checks: the gap before (a person with two step sign in set up, signed in without the code (aal1), reads tables that
# lack the policy); the version guard (a changed helper or a changed pattern stops the file, nothing changes); applies,
# and applies again; for a sample of each kind of table (tenant, platform, mixed; reachable by signed in people or not):
# aal1 of a person the rule covers is refused and aal2 is allowed, a member without two step sign in is unaffected,
# other businesses' rows stay hidden, the service role still works; a future grant on a server only table is covered
# too; the 130 new policies are exactly the existing pattern; the rollback restores pg_policies exactly (also when one
# target already had the policy), runs twice, and refuses a changed helper; reapply; and the guard: every table with
# row security carries the policy unless it is on EXCLUDE below, with a reason.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names claimed for the whole run; only what this run made is dropped, by its OID (tests/lib/name_claim.sh:
# a fixed default name let concurrent runs drop each other's database, CodeAnt on #777)
. "$REPO/tests/lib/own_state.sh" zella_mfa_policy_gap   # applied (sql/MANIFEST): the state just before it, then production now
DB=${DB:-zella_mfa_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zella_mfa_tpl_$$_$RANDOM}
# this suite drops and recreates DB: only a database named for this suite
[[ "$DB" =~ ^z[a-z0-9_]*mfa[a-z0-9_]*$ ]] && [ "$DB" != zlive ] || { echo "REFUSED: DB must be this suite's own database (z...mfa...), not '$DB'" >&2; exit 1; }
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build ${zown_until:+--until "$zown_until"} || { echo "could not build $DB"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
MIG="$REPO/sql/zella_mfa_policy_gap.sql"; RB="$REPO/sql/rollback/zella_mfa_policy_gap_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "$1"; }
apply() { "${P[@]}" -f "$MIG" > /dev/null 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }

# Tables with row security that may go without zella_mfa_required, one per line: "<table>|<reason>". Empty: every
# table needs it. Add a line only with the owner's approval and a reason (for example a table no signed in person can
# ever be granted).
EXCLUDE=""
excl_sql=$(printf '%s\n' "$EXCLUDE" | sed -n 's/^\([a-z0-9_]*\)|.\{10,\}$/'"'"'\1'"'"'/p' | paste -sd, -); excl_sql=${excl_sql:-"''"}
# production now has monthly partitions: reads go through the parent, so its policy covers them; guard.sh below refuses a
# partition that has a grant of its own
part_sql=""; zown_now && part_sql="and not c.relispartition"
missing() { q "select coalesce(string_agg(c.relname, ' ' order by c.relname), '') from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p') and c.relrowsecurity and c.relname not in ($excl_sql)
    $part_sql and not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = c.relname and p.policyname = 'zella_mfa_required')"; }
policies() { q "select coalesce(string_agg(format('%s.%s.%s %s %s %s %s %s [%s]', p.schemaname, p.tablename, p.policyname, p.permissive, p.roles, p.cmd,
  coalesce(p.qual, '-'), coalesce(p.with_check, '-'), coalesce(d.description, '-')), E'\n' order by p.schemaname, p.tablename, p.policyname), '')
  from pg_policies p left join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('%I.%I', p.schemaname, p.tablename)::regclass
  left join pg_description d on d.objoid = pp.oid and d.classoid = 'pg_policy'::regclass"; }

# as <sub or empty> <aal> <sql>: runs one scalar query as that signed in person (or as the service role when <sub> is
# "service"); prints the answer, or ERR:<message>
as() {
  local claims role=authenticated
  if [ "$1" = service ]; then claims='{"role":"service_role"}'; role=service_role
  else claims=$(printf '{"sub":"%s","role":"authenticated","aal":"%s"}' "$1" "$2"); fi
  printf '%s\n' "select set_config('zt.sql', :'sql', false), set_config('zt.claims', :'claims', false), set_config('zt.role', :'role', false) \\gset" \
    "do \$\$ declare r text; begin perform set_config('request.jwt.claims', current_setting('zt.claims'), true); execute 'set local role ' || current_setting('zt.role');
       begin execute current_setting('zt.sql') into r; raise notice 'R=%', r; exception when others then raise notice 'R=ERR:%', sqlerrm; end; end \$\$;" |
    "${P[@]}" -v sql="$3" -v claims="$claims" -v role="$role" -f - 2>&1 | sed -n 's/.*R=//p'
}

# ---------- people and businesses (test data only) ----------
E=e7000000-0000-0000-0000-000000000001   # admin of B1, two step sign in set up (the rule covers them)
N=e7000000-0000-0000-0000-000000000002   # owner of B1, no authenticator (the rule doesn't cover them)
X=e7000000-0000-0000-0000-000000000003   # owner of B2, no authenticator (another business)
A=e7000000-0000-0000-0000-000000000004   # active Zella Voice platform admin, no authenticator yet (always needs aal2)
B1=e7000000-0000-0000-0000-0000000000b1; B2=e7000000-0000-0000-0000-0000000000b2
q "insert into auth.users (id, email, email_confirmed_at) select u, 'mfa' || right(u::text, 1) || '@example.com', now() from unnest(array['$E','$N','$X','$A']::uuid[]) u" > /dev/null || exit 1
q "insert into auth.mfa_factors (user_id, status) values ('$E', 'verified'), ('$N', 'unverified')" > /dev/null || exit 1
q "insert into public.profiles (id) select u from unnest(array['$E','$N','$X','$A']::uuid[]) u on conflict do nothing" > /dev/null || exit 1
q "insert into public.businesses (id, name) values ('$B1', 'MFA Gap One'), ('$B2', 'MFA Gap Two')" > /dev/null || exit 1
q "insert into public.business_members (business_id, user_id, role, status) values ('$B1', '$E', 'admin', 'active'), ('$B1', '$N', 'owner', 'active'), ('$B2', '$X', 'owner', 'active')" > /dev/null || exit 1
q "update auth.users set invited_at = now() where id = '$A'" > /dev/null && q "insert into public.platform_admins (user_id, role, is_active) values ('$A', 'support_admin', true)" > /dev/null || exit 1
# rows in tables that signed in people can read today (tenant: three kinds of member policy; platform: everyone)
q "insert into public.business_capabilities (business_id, capability, enabled) values ('$B1', 'zt_mfa_gap', true), ('$B2', 'zt_mfa_gap', true)" > /dev/null || { echo "fixture business_capabilities"; exit 1; }
q "insert into public.restaurant_tables (business_id, name, max_party) values ('$B1', 'T1', 4), ('$B2', 'T1', 4)" > /dev/null || { echo "fixture restaurant_tables"; exit 1; }
q "insert into public.platform_emails (business_id, code, dedupe_key, to_email, subject, html, text_body, mandatory)
   select b, 'Z9', 'email:Z9:zt-mfa-gap-' || b, 'owner@example.com', 'Test', '<p>Test</p>', 'Test', false from unnest(array['$B1','$B2']::uuid[]) b" > /dev/null || { echo "fixture platform_emails"; exit 1; }
[ "$(q "select count(*) > 0 from public.industry_message_policy")" = t ] || q "insert into public.industry_message_policy (industry_key, policy) select key, '{}' from public.industries limit 1" > /dev/null
# rows in server only tables (no grant to signed in people today)
q "insert into public.ai_eval_runs (business_id, total, passed, business_passes) values ('$B1', 1, 1, true), ('$B2', 1, 1, true)" > /dev/null || { echo "fixture ai_eval_runs"; exit 1; }
q "insert into public.ledger_operation_keys (operation_key, business_id) values ('zt-mfa-gap-1', '$B1')" > /dev/null || { echo "fixture ledger_operation_keys"; exit 1; }
q "insert into public.money_ledger (operation_key, business_id, account, amount_minor) values ('zt-mfa-gap-1', '$B1', 'cash', 100)" > /dev/null || { echo "fixture money_ledger"; exit 1; }

# the reads: <who> <aal> -> "capabilities restaurant_tables platform_emails industry_message_policy"
COUNT_B1="select concat_ws(' ', (select count(*) from public.business_capabilities where capability = 'zt_mfa_gap'), (select count(*) from public.restaurant_tables where name = 'T1'), (select count(*) from public.platform_emails where code = 'Z9'), (select (count(*) > 0)::text from public.industry_message_policy))"
OTHER="select concat_ws(' ', (select count(*) from public.business_capabilities where business_id = '$B2'), (select count(*) from public.restaurant_tables where business_id = '$B2'), (select count(*) from public.platform_emails where business_id = '$B2'))"

if ! zown_now; then
# ---------- before: the gap ----------
before_missing=$(missing); n_missing=$(wc -w <<< "$before_missing")
[ "$n_missing" -gt 0 ] && ok "before: $n_missing tables with row security lack zella_mfa_required (the gap)" || bad "before: no gap found"
r=$(as "$E" aal1 "$COUNT_B1")
# restaurant_tables reads 0 already: its policy reads business_members as the caller, and business_members has the policy
[ "$r" = "1 0 1 true" ] && ok "before: a person with two step sign in set up, signed in WITHOUT the code, reads business_capabilities, platform_emails and industry_message_policy, which lack the policy ($r; restaurant_tables only indirectly shielded through business_members)" || bad "before: gap not reproduced: $r"
r=$(as "$E" aal1 "select count(*) from public.customers")
[ "$r" = "0" ] && ok "before: the same session reads nothing from a table that has the policy (customers)" || bad "before: customers $r"
N_BEFORE=$(as "$N" aal1 "$COUNT_B1"); A_BEFORE=$(as "$A" aal1 "select count(*) > 0 from public.industry_message_policy")
POL_BEFORE=$(policies)
RLS_BEFORE=$(q "select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r','p') and relrowsecurity")
PERM_BEFORE=$(q "select count(*) from pg_policies where permissive = 'PERMISSIVE'")
HELPER=$(q "select md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) || ' ' || md5(pg_get_functiondef('public.zella_pre_request()'::regprocedure))")

[ -f "$MIG" ] && [ -f "$RB" ] || { bad "sql/zella_mfa_policy_gap.sql or its rollback is missing"; echo; echo "$passes passed, $fails failed"; exit 1; }
else   # production now: the tables this file covered, by its mark on their policy; the reads as they were before it
  before_missing=$(q "select string_agg(c.relname, ' ' order by c.relname) from pg_policy pp join pg_class c on c.oid = pp.polrelid
    where pp.polname = 'zella_mfa_required' and obj_description(pp.oid, 'pg_policy') like 'zella_mfa_policy_gap:%'"); n_missing=$(wc -w <<< "$before_missing")
  [ "$n_missing" -gt 100 ] && ok "$n_missing tables carry this file's policy" || bad "only $n_missing tables carry this file's policy"
  N_BEFORE="1 1 1 true"; A_BEFORE=true
fi
if ! zown_now; then
# ---------- version guard ----------
DEF=$(q "select pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)")
q "create or replace function public.zella_mfa_satisfied() returns boolean language sql stable security definer set search_path = '' as \$\$ select true \$\$" > /dev/null
out=$("${P[@]}" -f "$MIG" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(policies)" = "$POL_BEFORE" ] && ok "a changed zella_mfa_satisfied stops the file (VERSION_MISMATCH) and changes nothing" || bad "helper guard: $(echo "$out" | grep -m1 ERROR)"
printf '%s\n' "$DEF" | "${P[@]}" -f - > /dev/null
q "alter policy zella_mfa_required on public.customers to authenticated, anon" > /dev/null
out=$("${P[@]}" -f "$MIG" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && ok "an existing zella_mfa_required policy that isn't the known pattern stops the file (VERSION_MISMATCH)" || bad "pattern guard: $(echo "$out" | grep -m1 ERROR)"
q "alter policy zella_mfa_required on public.customers to authenticated" > /dev/null
# a zella_mfa_required policy with no predicate (a restrictive policy that restricts nothing) is not the known pattern
q "create policy zella_mfa_required on public.vapi_refusals as restrictive for all to authenticated" > /dev/null
out=$("${P[@]}" -f "$MIG" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && ok "a zella_mfa_required policy with no predicate stops the file (VERSION_MISMATCH), it isn't skipped as covered" || bad "null pattern guard: $(echo "$out" | grep -m1 ERROR)"
q "drop policy zella_mfa_required on public.vapi_refusals" > /dev/null
[ "$(policies)" = "$POL_BEFORE" ] && [ "$(q "select md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) || ' ' || md5(pg_get_functiondef('public.zella_pre_request()'::regprocedure))")" = "$HELPER" ] \
  && ok "fixture restored exactly after the guard checks" || { bad "fixture not restored"; exit 1; }

# ---------- apply ----------
apply && ok "applies" || { bad "applies"; "${P[@]}" -f "$MIG" 2>&1 | grep -m3 ERROR; echo; echo "$passes passed, $fails failed"; exit 1; }
POL_AFTER=$(policies)
apply && [ "$(policies)" = "$POL_AFTER" ] && ok "applies again and changes nothing (idempotent)" || bad "second apply"
added=$(q "select count(*) from pg_policies p join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('%I.%I', p.schemaname, p.tablename)::regclass
  join pg_description d on d.objoid = pp.oid and d.classoid = 'pg_policy'::regclass where p.schemaname = 'public' and p.policyname = 'zella_mfa_required' and d.description like 'zella_mfa_policy_gap:%'")
[ "$added" = "$n_missing" ] && ok "adds the policy to exactly the $n_missing tables that lacked it, each marked as this file's" || bad "added $added, expected $n_missing"
fi
r=$(q "select count(*) from pg_policies where schemaname = 'public' and policyname = 'zella_mfa_required' and not (permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}'
  and qual = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)' and with_check = qual) and tablename in ($(printf '%s\n' $before_missing | sed "s/.*/'&'/" | paste -sd,))")
[ "$r" = "0" ] && ok "each new policy is the existing pattern: RESTRICTIVE, for all, to authenticated, using and with check (select zella_mfa_satisfied())" || bad "$r new policies differ from the pattern"
if ! zown_now; then
[ "$(q "select count(*) from pg_policies where permissive = 'PERMISSIVE'")" = "$PERM_BEFORE" ] && [ "$(q "select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r','p') and relrowsecurity")" = "$RLS_BEFORE" ] \
  && ok "no permissive policy added and row security still on for all $RLS_BEFORE tables (SEC-8)" || bad "permissive policies or row security changed"
[ "$(q "select md5(pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)) || ' ' || md5(pg_get_functiondef('public.zella_pre_request()'::regprocedure))")" = "$HELPER" ] \
  && ok "zella_mfa_satisfied and zella_pre_request unchanged" || bad "helper changed"
fi
# ---------- behaviour on reachable tables (tenant and platform) ----------
r=$(as "$E" aal1 "$COUNT_B1")
[ "$r" = "0 0 0 false" ] && ok "aal1, two step sign in set up: refused on business_capabilities, restaurant_tables, platform_emails (tenant) and industry_message_policy (platform): reads 0" || bad "aal1 enrolled after: $r"
r=$(as "$E" aal2 "$COUNT_B1")
[ "$r" = "1 1 1 true" ] && ok "aal2, same person: reads their own business's rows again ($r)" || bad "aal2 enrolled: $r"
r=$(as "$N" aal1 "$COUNT_B1")
[ "$r" = "$N_BEFORE" ] && [ "$r" = "1 1 1 true" ] && ok "a member with no verified authenticator (an unfinished one only), aal1: unaffected ($r, same as before)" || bad "member without MFA changed: before $N_BEFORE, after $r"
r=$(as "$A" aal1 "select count(*) > 0 from public.industry_message_policy"); r2=$(as "$A" aal2 "select count(*) > 0 from public.industry_message_policy")
[ "$A_BEFORE" = true ] && [ "$r" = false ] && [ "$r2" = true ] && ok "an active platform admin is covered as the helper says (aal1 refused, aal2 allowed; before: read at aal1)" || bad "platform admin: before $A_BEFORE, aal1 $r, aal2 $r2"
r=$(as "$E" aal2 "$OTHER"); r2=$(as "$N" aal1 "$OTHER"); r3=$(as "$X" aal2 "select count(*) from public.business_capabilities where business_id = '$B1'")
[ "$r" = "0 0 0" ] && [ "$r2" = "0 0 0" ] && [ "$r3" = "0" ] && ok "cross tenant reads still refused: B1 members at aal2 and aal1 see none of B2's rows, B2's owner sees none of B1's" || bad "cross tenant: $r / $r2 / $r3"
r=$(as "$X" aal1 "select count(*) from public.business_capabilities where capability = 'zt_mfa_gap'")
[ "$r" = "1" ] && ok "another business's owner without two step sign in reads only their own row" || bad "B2 owner: $r"
r=$(as "$E" aal1 "insert into public.business_capabilities (business_id, capability, enabled) values ('$B1', 'zt_write', true) returning 1")
[[ "$r" == ERR:* ]] && ok "aal1 write still refused" || bad "aal1 write: $r"

# ---------- server only tables: no new access, and covered if a grant is ever added ----------
for t in ai_eval_runs money_ledger billing_pack_catalog; do
  r=$(as "$E" aal2 "select count(*) from public.$t"); r2=$(as "$N" aal1 "select count(*) from public.$t")
  [[ "$r" == ERR:*permission* && "$r2" == ERR:*permission* ]] && ok "$t (server only): still refused to signed in people at aal1 and aal2 (the policy grants nothing)" || bad "$t: $r / $r2"
done
r=$(printf '%s\n' "begin;" "grant select, insert on public.ai_eval_runs to authenticated;" \
  "create policy zt_future on public.ai_eval_runs for all to authenticated using (public.zella_is_member(business_id)) with check (public.zella_is_member(business_id));" \
  "select set_config('request.jwt.claims', '{\"sub\":\"$E\",\"role\":\"authenticated\",\"aal\":\"aal1\"}', true); set local role authenticated;" \
  "select 'a1=' || count(*) from public.ai_eval_runs;" \
  "savepoint s; insert into public.ai_eval_runs (business_id, total, passed, business_passes) values ('$B1', 1, 1, true); rollback to savepoint s;" \
  "select set_config('request.jwt.claims', '{\"sub\":\"$E\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true);" \
  "select 'a2=' || count(*) from public.ai_eval_runs;" \
  "insert into public.ai_eval_runs (business_id, total, passed, business_passes) values ('$B1', 1, 1, true); select 'w2=ok';" \
  "rollback;" | psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$DB" -f - 2>&1 | tr '\n' ' ')
[[ "$r" == *a1=0* && "$r" == *"row-level security"* && "$r" == *a2=1* && "$r" == *w2=ok* ]] \
  && ok "a future grant and member policy on a server only table (ai_eval_runs, simulated and rolled back) is covered: aal1 reads 0 and can't insert, aal2 reads 1 and inserts" || bad "future grant: $r"
[ "$(q "select count(*) from public.ai_eval_runs")" = "2" ] && [ "$(q "select count(*) from pg_policies where policyname = 'zt_future'")" = "0" ] || bad "future grant simulation left something behind"

# ---------- service role ----------
r=$(as service "" "select string_agg(t, ' ') from (select c.relname t from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ($(printf '%s\n' $before_missing | sed "s/.*/'&'/" | paste -sd,)) and has_table_privilege('service_role', c.oid, 'select')) s")
bad_read=""; for t in $r; do x=$(as service "" "select count(*)::text from public.$t"); [[ "$x" =~ ^[0-9]+$ ]] || bad_read="$bad_read $t:$x"; done
[ -z "$bad_read" ] && ok "service role reads every one of the $(wc -w <<< "$r") new-policy tables it has a grant on" || bad "service role reads:$bad_read"
r=$(as service "" "select count(*)::text from public.money_ledger"); r2=$(as service "" "insert into public.business_capabilities (business_id, capability, enabled) values ('$B2', 'zt_service', true) returning 'ok'")
[ "$r" = "1" ] && [ "$r2" = "ok" ] && ok "service role server paths: reads money_ledger ($r) and writes business_capabilities" || bad "service role: $r / $r2"
r=$(as service "" "select public.zella_mfa_satisfied()::text"); r2=$(as service "" "select 'ok' from (select public.zella_pre_request()) s")
[ "$r" = "true" ] && [ "$r2" = "ok" ] && ok "service role passes the helper and the request check" || bad "service helper: $r / $r2"

# ---------- the guard ----------
m=$(missing)
[ -z "$m" ] && ok "guard: every table with row security carries zella_mfa_required (exclusions: $(printf '%s\n' "$EXCLUDE" | grep -c '|'))" || bad "guard: tables with row security but no zella_mfa_required: $m"

"$HERE/guard.sh" --db "$DB" > /dev/null; g=$?
if zown_now; then [ $g = 0 ] && ok "guard.sh: production now passes (the exact form on every table, nothing reachable without it)" || bad "guard.sh: $("$HERE/guard.sh" --db "$DB" | head -3)"; fi

if ! zown_now; then
# ---------- rollback ----------
rollback && [ "$(policies)" = "$POL_BEFORE" ] && ok "rollback restores pg_policies exactly (every schema, every column, comments)" || bad "rollback: $(diff <(echo "$POL_BEFORE") <(policies) | head -5)"
rollback && [ "$(policies)" = "$POL_BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(missing)" = "$before_missing" ] && ok "after rollback the same $n_missing tables lack it again" || bad "missing after rollback"
r=$(as "$E" aal1 "$COUNT_B1"); [ "$r" = "1 0 1 true" ] && ok "after rollback the aal1 reads are back to the previous behaviour" || bad "after rollback: $r"
# a target that already had the policy before the file ran: the file leaves it, the rollback keeps it
q "create policy zella_mfa_required on public.vapi_refusals as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))" > /dev/null
POL_PRE=$(policies)
apply && rollback && [ "$(policies)" = "$POL_PRE" ] && ok "a policy that was already there before the file (vapi_refusals) is skipped by it and kept by the rollback" || bad "pre-existing policy: $(diff <(echo "$POL_PRE") <(policies) | head -5)"
q "drop policy zella_mfa_required on public.vapi_refusals" > /dev/null
# the rollback refuses a changed helper
apply > /dev/null
q "create or replace function public.zella_mfa_satisfied() returns boolean language sql stable security definer set search_path = '' as \$\$ select true \$\$" > /dev/null
P2=$(policies); out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(policies)" = "$P2" ] && ok "the rollback refuses a changed zella_mfa_satisfied (VERSION_MISMATCH) and changes nothing" || bad "rollback guard: $(echo "$out" | grep -m1 ERROR)"
printf '%s\n' "$DEF" | "${P[@]}" -f - > /dev/null
[ "$(policies)" = "$POL_AFTER" ] && [ -z "$(missing)" ] && ok "reapplied state equals the first apply" || bad "reapply"
# the rollback refuses (DRIFT) a marked policy that lost its predicate, instead of dropping it
MARK="comment on policy zella_mfa_required on public.vapi_refusals is 'zella_mfa_policy_gap: two step sign in rule (sql/zella_mfa_enforcement.sql), added by sql/zella_mfa_policy_gap.sql'"
q "drop policy zella_mfa_required on public.vapi_refusals; create policy zella_mfa_required on public.vapi_refusals as restrictive for all to authenticated; $MARK" > /dev/null
P2=$(policies); out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *DRIFT* ]] && [ "$(policies)" = "$P2" ] && ok "the rollback refuses a marked policy with no predicate (DRIFT) and changes nothing" || bad "rollback null drift: $(echo "$out" | grep -m1 ERROR)"
q "drop policy zella_mfa_required on public.vapi_refusals; create policy zella_mfa_required on public.vapi_refusals as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied())); $MARK" > /dev/null
[ "$(policies)" = "$POL_AFTER" ] || { bad "fixture not restored after the rollback drift check"; exit 1; }

# ---------- production's backup tables (owner decision S1): optional, protected, restored exactly ----------
# backup_20261104_presets, _records and _types exist only in production. Fakes here: presets with row security OFF and
# grants to anon and authenticated (table and column); records like production (on, no grants, no policy); types
# missing (the file must skip it without refusing). A PUBLIC grant or another policy is refused, checked first.
BK="'backup_20261104_presets','backup_20261104_records','backup_20261104_types'"
state() { policies; q "select coalesce(string_agg(format('%s rls=%s force=%s', relname, relrowsecurity, relforcerowsecurity), E'\n' order by relname), '')
  from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r','p')"
  q "select coalesce(string_agg(format('%s %s %s %s %s %s', c.relname, g.col, g.grantee::regrole, g.grantor::regrole, g.privilege_type, g.is_grantable), E'\\n' order by c.relname, g.col, g.grantee::regrole::text, g.privilege_type), '')
  from pg_class c cross join lateral (select '-'::name col, x.* from aclexplode(c.relacl) x union all
    select a.attname, x.* from pg_attribute a cross join lateral aclexplode(a.attacl) x where a.attrelid = c.oid and a.attnum > 0) g
  where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','p')"; }
rollback || bad "rollback before the backup table checks"
q "create table public.backup_20261104_presets (id int primary key, payload text)" > /dev/null
q "insert into public.backup_20261104_presets values (1, 'x')" > /dev/null
q "grant select on public.backup_20261104_presets to anon; grant select, insert on public.backup_20261104_presets to authenticated; grant update (payload) on public.backup_20261104_presets to authenticated" > /dev/null
q "create table public.backup_20261104_records (id int primary key); alter table public.backup_20261104_records enable row level security" > /dev/null
# write the owner's default privileges out once, so the grant and revoke checks below can put the ACL back as it was
q "grant select on public.backup_20261104_records to public; revoke select on public.backup_20261104_records from public" > /dev/null
S0=$(state)
rbout() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
# refused before anything changes: a grant to PUBLIC (table or column) or a policy other than zella_mfa_required on a
# backup table would stay in force after the file (row security keeps what a permissive policy admits)
for setup in "grant select on public.backup_20261104_records to public|revoke select on public.backup_20261104_records from public|a table grant to PUBLIC" \
             "grant select (id) on public.backup_20261104_records to public|revoke select (id) on public.backup_20261104_records from public|a column grant to PUBLIC" \
             "create policy bk_read on public.backup_20261104_presets for select to authenticated using (true)|drop policy bk_read on public.backup_20261104_presets|a permissive policy of its own" \
             "create table public.zella_mfa_policy_gap_prior (tbl text primary key)|drop table public.zella_mfa_policy_gap_prior|a record table without this file's marker"; do
  IFS='|' read -r mk undo what <<< "$setup"
  q "$mk" > /dev/null; SX=$(state); out=$("${P[@]}" -f "$MIG" 2>&1)
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$SX" ] && ok "backups: $what stops the file (VERSION_MISMATCH) and changes nothing" || bad "backups, $what: $(echo "$out" | grep -m1 -E 'ERROR|NOTICE')"
  q "$undo" > /dev/null
done
[ "$(state)" = "$S0" ] || { bad "backup fixture not restored after the refusal checks: $(diff <(echo "$S0") <(state) | head -6)"; exit 1; }
r=$(as "$E" aal1 "select count(*) from public.backup_20261104_presets")
[ "$r" = "1" ] && ok "backups before: a fake backup table with row security off and grants is readable by an aal1 session (the exposure S1 closes)" || bad "backup fixture: $r"
out=$("${P[@]}" -f "$MIG" 2>&1); code=$?
[ $code = 0 ] && [[ "$out" == *"protected: backup_20261104_presets, backup_20261104_records"* && "$out" == *"not present: backup_20261104_types"* ]] \
  && ok "applies with two backup tables present and one missing, and says which were protected" || bad "backup apply ($code): $(echo "$out" | grep -m2 -E 'ERROR|NOTICE')"
r=$(q "select string_agg(format('%s:%s', c.relname, c.relrowsecurity), ' ' order by c.relname) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ($BK)")
r2=$(q "select count(*) from pg_class c cross join lateral aclexplode(c.relacl) x where c.relname in ($BK) and x.grantee in ('anon'::regrole, 'authenticated'::regrole)")
r3=$(q "select count(*) from pg_attribute a join pg_class c on c.oid = a.attrelid cross join lateral aclexplode(a.attacl) x where c.relname in ($BK) and x.grantee in ('anon'::regrole, 'authenticated'::regrole)")
[ "$r" = "backup_20261104_presets:t backup_20261104_records:t" ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && ok "backups: row security on, no table or column grant left to anon or authenticated" || bad "backups protected: $r / $r2 / $r3"
r=$(q "select count(*) from pg_policies p join pg_policy pp on pp.polname = p.policyname and pp.polrelid = format('%I.%I', p.schemaname, p.tablename)::regclass
  join pg_description d on d.objoid = pp.oid and d.classoid = 'pg_policy'::regclass where p.policyname = 'zella_mfa_required' and p.tablename in ($BK)
  and p.permissive = 'RESTRICTIVE' and p.roles = '{authenticated}' and d.description like 'zella_mfa_policy_gap:%'")
[ "$r" = 2 ] && [ -z "$(missing)" ] && ok "backups carry the marked MFA policy; the guard finds no table without it" || bad "backup policies: $r, missing: $(missing)"
r=$(as "$E" aal2 "select count(*) from public.backup_20261104_presets"); r2=$(as "" anon "select 1")
[[ "$r" == ERR:*permission* ]] && ok "backups: even an aal2 member is refused now" || bad "backup read after: $r"
r=$(q "select string_agg(format('%s rls=%s grants=%s', tbl, rls_was_on, coalesce(array_length(prior_grants, 1), 0)), ' ' order by tbl) from public.zella_mfa_policy_gap_prior")
[ "$r" = "backup_20261104_presets rls=f grants=4 backup_20261104_records rls=t grants=0" ] && ok "the previous state is recorded for the rollback ($r)" || bad "recorded: $r"
S1=$(state); apply && [ "$(state)" = "$S1" ] && ok "backups: applies again and changes nothing (the recorded previous state isn't overwritten)" || bad "backup second apply"
# a marked backup policy changed after the file ran: the rollback refuses (DRIFT) instead of dropping it
q "alter policy zella_mfa_required on public.backup_20261104_presets using (false) with check (false)" > /dev/null
S2=$(state); out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *DRIFT* ]] && [ "$(state)" = "$S2" ] && ok "backups: the rollback refuses a changed marked backup policy (DRIFT) and changes nothing" || bad "backup drift: $(echo "$out" | grep -m1 ERROR)"
q "alter policy zella_mfa_required on public.backup_20261104_presets using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))" > /dev/null
[ "$(state)" = "$S1" ] || { bad "backup fixture not restored after the drift check"; exit 1; }
# a backup table changed after the file ran (grant, row security, another policy): the rollback refuses (DRIFT) before
# it restores or deletes anything, and keeps the record
for setup in "grant select on public.backup_20261104_records to authenticated|revoke select on public.backup_20261104_records from authenticated|a grant to authenticated added after" \
             "grant select on public.backup_20261104_records to public|revoke select on public.backup_20261104_records from public|a grant to PUBLIC added after" \
             "alter table public.backup_20261104_presets disable row level security|alter table public.backup_20261104_presets enable row level security|row security turned off after" \
             "create policy bk_read on public.backup_20261104_records for select to authenticated using (true)|drop policy bk_read on public.backup_20261104_records|a policy added after" \
             "alter table public.backup_20261104_records rename to zt_bk_moved|alter table public.zt_bk_moved rename to backup_20261104_records|a recorded table that is gone" \
             "update public.zella_mfa_policy_gap_prior set tbl_oid = 1 where tbl = 'backup_20261104_records'|update public.zella_mfa_policy_gap_prior set tbl_oid = 'public.backup_20261104_records'::regclass where tbl = 'backup_20261104_records'|a recorded table that is not the same relation (oid)"; do
  IFS='|' read -r mk undo what <<< "$setup"
  q "$mk" > /dev/null; SX=$(state); REC=$(q "select string_agg(format('%s %s %s', tbl, rls_was_on, prior_grants), ' ' order by tbl) from public.zella_mfa_policy_gap_prior" 2>&1); out=$(rbout)
  [[ "$out" == *DRIFT* ]] && [ "$(state)" = "$SX" ] && [ "$(q "select string_agg(format('%s %s %s', tbl, rls_was_on, prior_grants), ' ' order by tbl) from public.zella_mfa_policy_gap_prior" 2>&1)" = "$REC" ] \
    && ok "backups: rollback refuses $what (DRIFT), changes nothing and keeps the record" || bad "backups rollback, $what: $(echo "$out" | grep -m1 -E 'ERROR|NOTICE')"
  q "$undo" > /dev/null
done
[ "$(state)" = "$S1" ] || { bad "backup fixture not restored after the rollback drift checks"; exit 1; }
# a record that names the right table but another relation: apply refuses too, instead of trusting it
q "update public.zella_mfa_policy_gap_prior set tbl_oid = 1 where tbl = 'backup_20261104_records'" > /dev/null; SX=$(state); out=$("${P[@]}" -f "$MIG" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$SX" ] && ok "backups: apply refuses a recorded previous state that conflicts with the table (VERSION_MISMATCH)" || bad "backups conflicting record: $(echo "$out" | grep -m1 -E 'ERROR|NOTICE')"
q "update public.zella_mfa_policy_gap_prior set tbl_oid = 'public.backup_20261104_records'::regclass where tbl = 'backup_20261104_records'" > /dev/null
[ "$(state)" = "$S1" ] || { bad "backup fixture not restored after the conflicting record check"; exit 1; }
# a backup table this file already protected whose record row is gone (deleted by hand): apply refuses instead of
# recording the protected state as the previous one, which the rollback would then "restore" (CodeAnt on #776)
ROW=$(q "select format('(%L, %s, %L, %L)', tbl, tbl_oid, rls_was_on, prior_grants) from public.zella_mfa_policy_gap_prior where tbl = 'backup_20261104_records'")
q "delete from public.zella_mfa_policy_gap_prior where tbl = 'backup_20261104_records'" > /dev/null; SX=$(state); out=$("${P[@]}" -f "$MIG" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$SX" ] && [ "$(q "select count(*) from public.zella_mfa_policy_gap_prior where tbl = 'backup_20261104_records'")" = 0 ] \
  && ok "backups: apply refuses a protected backup table whose record row is missing (VERSION_MISMATCH), nothing recorded" || bad "backups missing record: $(echo "$out" | grep -m1 -E 'ERROR|NOTICE')"
q "insert into public.zella_mfa_policy_gap_prior (tbl, tbl_oid, rls_was_on, prior_grants) values $ROW" > /dev/null
[ "$(state)" = "$S1" ] || { bad "backup fixture not restored after the missing record check"; exit 1; }
rollback && [ "$(state)" = "$S0" ] && ok "backups: rollback restores row security, table and column grants and policies exactly, and removes its record table" || bad "backup rollback: $(diff <(echo "$S0") <(state) | head -6)"
rollback && [ "$(state)" = "$S0" ] && ok "backups: rollback runs twice" || bad "backup second rollback"
r=$(as "$E" aal1 "select count(*) from public.backup_20261104_presets"); [ "$r" = "1" ] && ok "backups: after rollback the previous access is back exactly (aal1 reads again)" || bad "backup after rollback: $r"
q "drop table public.backup_20261104_presets, public.backup_20261104_records" > /dev/null
fi
echo; echo "$passes passed, $fails failed"
[ "$fails" = 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
