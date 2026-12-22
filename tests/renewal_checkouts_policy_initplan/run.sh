#!/usr/bin/env bash
# The renewal checkout read rule reads who is signed in once per query (audit SB2, sql/zella_renewal_checkouts_policy_
# initplan.sql), on an ISOLATED copy of production's schema (tests/lib/build_live.sh), never production (QA-1). Made up
# people and businesses only (SEC-4). BEFORE=1 runs the same checks with a file that changes nothing.
# Checks: no rule in public, storage or realtime has a bare auth.uid(), auth.jwt(), auth.role() or auth.email(); who can
# read, add, change or delete a renewal checkout is exactly the same before, after and after the rollback, for every
# kind of person (each member role, a suspended and a deleted member, another business's owner, each platform admin
# role, anonymous, signed in without an id, an owner who still owes the two step code, the server); the plan reads
# the person once; apply, twice, rollback exact, twice, apply again; drift, a missing archive and repeatable read refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zrcpol_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrcpol_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
NOOP=""
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; [ -z "$NOOP" ] || rm -f "$NOOP"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_renewal_checkouts_policy_initplan > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
F="$REPO/sql/zella_renewal_checkouts_policy_initplan.sql"; RB="$REPO/sql/rollback/zella_renewal_checkouts_policy_initplan_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then NOOP=$(mktemp); printf 'begin;\ncommit;\n' > "$NOOP"; F=$NOOP; fi
A=5b200000-0000-4000-8000-0000000000a1; B=5b200000-0000-4000-8000-0000000000b1; C=5b200000-0000-4000-8000-0000000000c1
U=5b200000-0000-4000-8000-0000000001   # + two digits

# --- people: 01 owner of A, 02 admin, 03 manager, 04 staff, 05 viewer, 06 invited owner of C, 07 suspended owner of C,
# 08 a deleted member of A, 09 owner of B, 10 owner of B's partner role admin in A, 11 to 17 platform admins by role,
# 18 a platform admin turned off, 19 signed in, no business, 20 owner of A who still owes the two step code
q "set session_replication_role = replica;
 insert into auth.users (id, email) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'person' || n || '@policy.test' from generate_series(1, 20) n;
 insert into public.businesses (id, name) values ('$A', 'Maple Test Salon'), ('$B', 'Birch Test Salon'), ('$C', 'Cedar Test Salon');
 insert into public.business_members (business_id, user_id, role, status) values
   ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'), ('$A','${U}03','manager','active'), ('$A','${U}04','staff','active'),
   ('$A','${U}05','viewer','active'), ('$C','${U}06','owner','invited'), ('$C','${U}07','owner','suspended'), ('$A','${U}08','owner','active'),
   ('$B','${U}09','owner','active'), ('$B','${U}10','owner','active'), ('$A','${U}10','admin','active'), ('$A','${U}20','owner','active');
 delete from public.business_members where user_id = '${U}08';
 insert into public.platform_admins (user_id, role, is_active) values ('${U}11','zella_owner',true), ('${U}12','super_admin',true),
   ('${U}13','platform_operations',true), ('${U}14','billing_admin',true), ('${U}15','support_admin',true), ('${U}16','security_admin',true),
   ('${U}17','read_only_admin',true), ('${U}18','super_admin',false);
 insert into auth.mfa_factors (user_id, friendly_name, status) values ('${U}20', 'test', 'verified');
 insert into public.renewal_checkouts (business_id, subscription_id, kind, tier, billing_interval, amount_minor, plan_amount_minor, period_start, period_end, idempotency_key, consent_sha256)
   select b, gen_random_uuid(), (select (regexp_match(pg_get_constraintdef(oid), '''([a-z_]+)'''))[1] from pg_constraint where conrelid = 'public.renewal_checkouts'::regclass and pg_get_constraintdef(oid) like '%kind%' limit 1),
          'core', 'monthly', 23900, 23900, now(), now() + interval '1 month', 'policy-test-key-' || right(b::text, 2), repeat('a', 64)
     from unnest(array['$A','$B','$C']::uuid[]) b" > /dev/null || { echo "FAIL fixtures"; exit 1; }

# production's own grant for the server (Supabase's default privileges, read only 22 Dec 2026), which the isolated build
# leaves out
q "grant all on public.renewal_checkouts to service_role" > /dev/null || { echo "FAIL server grant"; exit 1; }

# one person (role, claims) and one command, in a transaction that is always undone: the rows it touched, or the refusal
one() { local r; r=$("${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "select set_config('request.jwt.claims', '$2', true)" -c "set local role $1" -c "$3" -c "rollback" 2>&1)
  if grep -q 'ERROR:' <<< "$r"; then grep -m1 'ERROR:' <<< "$r" | sed -E 's/^.*ERROR: +//'; else sed 1d <<< "$r" | grep -v '^$' | sort | tr '\n' ' '; fi; }
matrix() {
  local n who role claims c
  for n in 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 anon noid server; do
    case $n in anon) role=anon; claims='{"role":"anon"}';; noid) role=authenticated; claims='{"role":"authenticated","aal":"aal2"}';;
      server) role=service_role; claims='{"role":"service_role"}';;
      20) role=authenticated; claims="{\"sub\":\"${U}20\",\"role\":\"authenticated\",\"aal\":\"aal1\"}";;
      *) role=authenticated; claims="{\"sub\":\"${U}$n\",\"role\":\"authenticated\",\"aal\":\"aal2\"}";; esac
    echo "$n select: $(one $role "$claims" "select right(business_id::text, 2) from public.renewal_checkouts")"
    echo "$n select one business: $(one $role "$claims" "select right(business_id::text, 2) from public.renewal_checkouts where business_id = '$A'")"
    echo "$n insert: $(one $role "$claims" "insert into public.renewal_checkouts (business_id, subscription_id, kind, tier, billing_interval, amount_minor, plan_amount_minor, period_start, period_end, idempotency_key, consent_sha256) select business_id, gen_random_uuid(), kind, tier, billing_interval, 1, 1, period_start, period_end, 'policy-test-new', consent_sha256 from public.renewal_checkouts limit 1 returning 'added'")"
    echo "$n update: $(one $role "$claims" "update public.renewal_checkouts set failure_reason = 'x' returning right(business_id::text, 2)")"
    echo "$n delete: $(one $role "$claims" "delete from public.renewal_checkouts returning right(business_id::text, 2)")"
  done; }
BARE="select count(*) from pg_policies where schemaname in ('public', 'storage', 'realtime')
  and regexp_replace(coalesce(qual, '') || ' ' || coalesce(with_check, ''), '\( SELECT auth\.(uid|jwt|role|email)\(\) AS \w+\)', '', 'g') ~ 'auth\.(uid|jwt|role|email)\(\)'"
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'p ' || schemaname || '.' || tablename || '.' || policyname || permissive || roles::text || cmd || coalesce(qual, '') || '|' || coalesce(with_check, '') x from pg_policies
 union all select 'o ' || oid::text || polname from pg_policy
 union all select 'r ' || grantee || ' ' || table_name || ' ' || privilege_type from information_schema.table_privileges where table_schema = 'public'
 union all select 's ' || relname || relrowsecurity || relforcerowsecurity from pg_class where relnamespace = 'public'::regnamespace
 union all select 'f ' || p.oid::regprocedure || md5(pg_get_functiondef(p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
 union all select 'a ' || migration || signature || definition_md5 from public.zella_function_archive) t"
OTHERS="select md5(string_agg(schemaname || tablename || policyname || permissive || roles::text || cmd || coalesce(qual, '') || '|' || coalesce(with_check, ''), E'\n' order by schemaname, tablename, policyname)) from pg_policies where policyname <> 'renewal_checkouts_owner_read'"
PLAN="explain (costs off) select * from public.renewal_checkouts"
plan() { one authenticated "{\"sub\":\"${U}01\",\"role\":\"authenticated\",\"aal\":\"aal2\"}" "$PLAN"; }

BEFORE_SNAP=$(q "$SNAP"); BEFORE_OTHERS=$(q "$OTHERS"); M0=$(matrix)
# what the rule must allow, stated on its own so an identical but wrong matrix can't pass
bads=""
sees() { grep "^$1 select:" <<< "$M0" | sed 's/^[^:]*: *//; s/ *$//'; }
[ "$(sees 01)" = "a1" ] || bads+=" owner:$(sees 01)"
[ "$(sees 09)" = "b1" ] || bads+=" other owner:$(sees 09)"
[ "$(sees 10)" = "b1" ] || bads+=" owner of B, admin of A:$(sees 10)"
[ "$(sees server)" = "a1 b1 c1" ] || bads+=" server:$(sees server)"
for n in 02 03 04 05 06 07 08 11 12 13 14 15 16 17 18 19 20 noid; do [ -z "$(sees $n)" ] || bads+=" $n:$(sees $n)"; done
[ "$(sees anon)" = "permission denied for table renewal_checkouts" ] || bads+=" anon:$(sees anon)"
[ -z "$bads" ] && ok "today: only the business's active owner (and the server) reads a checkout" || bad "today's access:$bads"
n=$(grep -E '^(..|anon|noid) (insert|update|delete): ' <<< "$M0" | grep -vc 'permission denied')
[ "$n" = 0 ] && ok "today: nobody signed in can add, change or delete one" || bad "writes: $(grep -E '^(..|anon|noid) (insert|update|delete): ' <<< "$M0" | grep -v 'permission denied' | head -3)"

[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "repeatable read not refused"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
r=$(q "$BARE"); [ "$r" = 0 ] && ok "no rule in public, storage or realtime reads the person once per row" || bad "$r rule(s) with a bare auth call"
M1=$(matrix); total=$(wc -l <<< "$M0")
[ "$M1" = "$M0" ] && ok "access is identical after, all $total person and command pairs" || bad "access changed: $(diff <(echo "$M0") <(echo "$M1") | head -4)"
[ "$(q "$OTHERS")" = "$BEFORE_OTHERS" ] && ok "every other rule is untouched" || bad "another rule changed"
# (business_members' own two step rule already gives the plan InitPlans, so the row filter itself is checked)
r=$(plan); grep -q 'InitPlan' <<< "$r" && ! grep -q "current_setting('request.jwt" <<< "$r" && ok "the query plan has no per row read of the person" || bad "the plan still reads the person in a row filter"

"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (rules, grants, row security, functions, archive)" || bad "rollback not exact"
[ "$(matrix)" = "$M0" ] && ok "access is identical after the rollback" || bad "access changed by the rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"

# drift, both ways: a wider rule, a wider role, a second rule, a missing archive
drift() { local r; q "$2" > /dev/null || bad "drift set up: $1"; r=$("${P[@]}" -f "$4" 2>&1 | code); [ "$r" = "$5" ] && ok "$1: $5" || bad "$1: got '$r'"; q "$3" > /dev/null || bad "drift undo: $1"; }
OLDQ="exists (select 1 from public.business_members m where m.business_id = renewal_checkouts.business_id and m.user_id = auth.uid() and m.role = 'owner' and m.status = 'active')"
NEWQ=${OLDQ/auth.uid()/(select auth.uid())}
AP="alter policy renewal_checkouts_owner_read on public.renewal_checkouts"
drift "apply with a changed condition" "$AP using (true)" "$AP using ($OLDQ)" "$F" VERSION_MISMATCH
drift "apply with a wider role" "$AP to public" "$AP to authenticated" "$F" VERSION_MISMATCH
drift "apply with a second rule on the table" "create policy extra on public.renewal_checkouts for select to authenticated using (false)" "drop policy extra on public.renewal_checkouts" "$F" VERSION_MISMATCH
drift "apply over the new condition without its archive" "$AP using ($NEWQ)" "$AP using ($OLDQ)" "$F" VERSION_MISMATCH
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "a refused apply changes nothing" || bad "a refused apply changed something"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "re-apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
drift "roll back a changed condition" "$AP using (false)" "$AP using ($NEWQ)" "$RB" ROLLBACK_DRIFT
drift "roll back without the archive" "create table zarch as select * from public.zella_function_archive where migration = 'zella_renewal_checkouts_policy_initplan'; delete from public.zella_function_archive where migration = 'zella_renewal_checkouts_policy_initplan'" \
  "insert into public.zella_function_archive select * from zarch; drop table zarch" "$RB" ROLLBACK_ARCHIVE
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "rolls back exactly after all that" || bad "last rollback"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
