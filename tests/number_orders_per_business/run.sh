#!/usr/bin/env bash
# sql/zella_number_orders_per_business.sql (owner, 14 Dec 2026) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4): made up numbers, nothing calls a provider.
# Checks:
#   - before the file, a business's open purchase drops out of the 50 newest orders once 50 newer orders exist for other
#     businesses, and the list can't be asked for one business (these checks must fail);
#   - with a business, the list returns only that business's orders, newest first, however many newer orders other
#     businesses have; without one it is exactly as before (the 50 newest of all, the limit still 1 to 200);
#   - only an admin with businesses.view reads it; signed in users and the public can't call it;
#   - applies twice; the rollback refuses at repeatable read and on a function changed or dropped since, restores every
#     definition and grant exactly and runs twice; applies again after it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-znpb_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-znpb_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_number_orders_per_business.sql"; RB="$REPO/sql/rollback/zella_number_orders_per_business_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
# every definition and grant this file touches, both list signatures included ('absent' when a function doesn't exist)
defs() { q "select md5(string_agg(s || ':' || coalesce(md5(pg_get_functiondef(to_regprocedure(s))) || ':' || coalesce((select proacl::text from pg_proc where oid = to_regprocedure(s)), 'default'), 'absent'), '|' order by s))
  from unnest(array['public.zella_number_orders_list(uuid,integer)', 'public.zella_number_orders_list(uuid,integer,uuid)']) s"; }

OWNER=e9200000-0000-4000-8000-000000000001; OPS=e9200000-0000-4000-8000-000000000002; SUPPORT=e9200000-0000-4000-8000-000000000003
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@orders.test', now()), ('$OPS', 'ops@orders.test', now()), ('$SUPPORT', 'support@orders.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations'), ('$SUPPORT', 'support_admin') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view'), ('platform_operations', 'telephony.manage') on conflict do nothing;
   delete from public.platform_role_permissions where role = 'support_admin' and permission = 'businesses.view'" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
biz() { q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('$1', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago') returning id" | head -1; }
A=$(biz "Alpha Salon"); B=$(biz "Bravo Salon"); C=$(biz "Charlie Salon")
key() { cat /proc/sys/kernel/random/uuid; }
req() { srv "select public.zella_number_order_request('$OPS', 'purchase', '$2', '$1', null, 'New business number', '$(key)') ->> 'id'"; }

# Alpha asks for its number first; then 60 newer orders for other businesses (made up numbers, never bought)
OA=$(req "$A" "+15125550401")
[[ "$OA" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL Alpha's order: $OA"; ZCLAIM_STATUS=1; exit 1; }
q "update public.number_orders set created_at = now() - interval '2 hours' where id = '$OA'" > /dev/null
q "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason, status, created_at)
   select 'purchase', '+1512556' || lpad(g::text, 4, '0'), case when g % 2 = 0 then '$B'::uuid else '$C'::uuid end, gen_random_uuid(), '$OPS',
          'New business number', case when g % 3 = 0 then 'rejected' else 'requested' end, now() - interval '1 hour' + g * interval '1 second'
     from generate_series(1, 60) g" > /dev/null || bad "other businesses' orders"
OB=$(q "select id from public.number_orders where business_id = '$B' order by created_at desc limit 1")
ids() { srv "select coalesce(string_agg(o ->> 'id', ',' order by ord), '') from jsonb_array_elements(public.zella_number_orders_list($1)) with ordinality x(o, ord)"; }
has() { case ",$1," in *",$2,"*) echo yes;; *) echo no;; esac; }

# ---- before the file (the gap: these must fail)
before=0
[ "$(has "$(ids "'$OPS', 50")" "$OA")" = yes ] || before=$((before + 1))
[ "$(has "$(ids "'$OPS', 50, '$A'")" "$OA")" = yes ] || before=$((before + 1))
[ "$before" = 2 ] && ok "before the file: Alpha's open purchase is not among the 50 newest, and the list can't be asked for one business (the gap)" || bad "before ($before of 2 failed)"
base=$(defs)
all_before=$(srv "select md5(public.zella_number_orders_list('$OPS', 50)::text)")

# ---- apply twice
applied=1
out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && ok "the file applies" || { bad "apply: $(echo "$out" | grep -m1 -E 'ERROR|No such file')"; applied=0; }
d1=$(defs); out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "the file applies again, changing nothing" || bad "second apply: $(echo "$out" | grep -m1 -E 'ERROR|No such file')"
chk "only the new list remains (no second overload)" "$(q "select string_agg(oid::regprocedure::text, ',') from pg_proc where proname = 'zella_number_orders_list' and pronamespace = 'public'::regnamespace")" \
  "zella_number_orders_list(uuid,integer,uuid)"

# ---- one business
a=$(ids "'$OPS', 50, '$A'")
chk "Alpha's list holds its open purchase, even with 60 newer orders elsewhere" "$a" "$OA"
b=$(ids "'$OPS', 50, '$B'")
chk "Bravo's list holds only Bravo's 30 orders" "$(srv "select count(*) from public.number_orders where id = any(string_to_array('$b', ',')::uuid[]) and business_id = '$B'")/$(echo "$b" | tr ',' '\n' | grep -c .)" "30/30"
chk "newest first" "${b%%,*}" "$OB"
chk "the limit still applies to one business" "$(ids "'$OPS', 5, '$B'" | tr ',' '\n' | grep -c .)" 5
chk "a business with no orders: an empty list" "$(srv "select public.zella_number_orders_list('$OPS', 50, gen_random_uuid())::text")" "[]"
chk "the business's own fields as before (status, name, can_decide)" \
  "$(srv "select (o ->> 'status') || '/' || (o ->> 'business_name') || '/' || (o ->> 'can_decide') from jsonb_array_elements(public.zella_number_orders_list('$OWNER', 50, '$A')) o")" "requested/Alpha Salon/true"

# ---- no business: exactly as before
chk "without a business: the same 50 newest orders as before the file" "$(srv "select md5(public.zella_number_orders_list('$OPS', 50)::text)")" "$all_before"
chk "a null business is the same as none" "$(srv "select md5(public.zella_number_orders_list('$OPS', 50, null)::text)")" "$all_before"
chk "without a business Alpha's order is still not among the 50 newest (unchanged)" "$(has "$(ids "'$OPS', 50")" "$OA")" no
chk "the default limit is still 50" "$(srv "select jsonb_array_length(public.zella_number_orders_list('$OPS'))")" 50
chk "at most 200" "$(srv "select jsonb_array_length(public.zella_number_orders_list('$OPS', 1000))")" 61
chk "named arguments, as the edge function sends them" "$(srv "select jsonb_array_length(public.zella_number_orders_list(p_actor => '$OPS', p_limit => 50, p_business => '$A'))")" 1

# ---- who may read it
chk "an admin without businesses.view can't read one business's orders" "$(srv "select public.zella_number_orders_list('$SUPPORT', 50, '$A')")" "ERROR:  NOT_ALLOWED"
chk "nor all of them" "$(srv "select public.zella_number_orders_list('$SUPPORT', 50)")" "ERROR:  NOT_ALLOWED"
for role in authenticated anon; do
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.zella_number_orders_list('$OWNER', 50, '$A')" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* ]] && ok "$role can't call the list" || bad "$role list: $v"
done
chk "grants as before: only the server runs it" "$(q "select proacl::text from pg_proc where oid = to_regprocedure('public.zella_number_orders_list(uuid,integer,uuid)')")" \
  "{postgres=X/postgres,service_role=X/postgres}"

if [ "$applied" = 1 ]; then
  # ---- the rollback refuses what it can't do exactly
  pre=$(defs)
  out=$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)
  case "$out" in *ISOLATION_REQUIRED*) ok "the rollback refuses repeatable read";; *) bad "the rollback refuses repeatable read (got: ${out:0:160})";; esac
  chk "nothing undone at repeatable read" "$(defs)" "$pre"
  saved=$(mktemp); "${P[@]}" -d "$DB" -c "select pg_get_functiondef('public.zella_number_orders_list(uuid,integer,uuid)'::regprocedure)" > "$saved"
  q "drop function public.zella_number_orders_list(uuid, integer, uuid)" > /dev/null
  out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
  case "$out" in *ROLLBACK_DRIFT*) ok "the rollback stops on the list dropped since";; *) bad "the rollback stops on the list dropped since (got: ${out:0:160})";; esac
  chk "the old list is not recreated" "$(q "select to_regprocedure('public.zella_number_orders_list(uuid,integer)') is null")" t
  "${P[@]}" -d "$DB" -f "$saved" > /dev/null 2>&1
  q "revoke all on function public.zella_number_orders_list(uuid, integer, uuid) from public, anon, authenticated; grant execute on function public.zella_number_orders_list(uuid, integer, uuid) to service_role" > /dev/null
  chk "the test put the list back" "$(defs)" "$pre"
  q "create or replace function public.zella_number_orders_list(p_actor uuid, p_limit integer default 50, p_business uuid default null) returns jsonb language sql stable as \$\$ select '[]'::jsonb \$\$" > /dev/null
  out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
  case "$out" in *ROLLBACK_DRIFT*) ok "the rollback stops on the list changed since";; *) bad "the rollback stops on the list changed since (got: ${out:0:160})";; esac
  "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && bad "the file applies over a changed list" || ok "the file refuses a list changed since (VERSION_MISMATCH)"
  "${P[@]}" -d "$DB" -f "$saved" > /dev/null 2>&1; rm -f "$saved"
  q "revoke all on function public.zella_number_orders_list(uuid, integer, uuid) from public, anon, authenticated; grant execute on function public.zella_number_orders_list(uuid, integer, uuid) to service_role" > /dev/null
  chk "the test put the list back again" "$(defs)" "$pre"

  # ---- rollback
  out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back" || bad "rollback: $(echo "$out" | grep -m1 ERROR)"
  out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back again" || bad "second rollback: $(echo "$out" | grep -m1 ERROR)"
  chk "after the rollback every definition and grant is exactly as before" "$(defs)" "$base"
  chk "after the rollback the archive is empty for this file" "$(q "select count(*) from public.zella_function_archive where migration = 'zella_number_orders_per_business'")" 0
  chk "after the rollback the list answers as before" "$(srv "select md5(public.zella_number_orders_list('$OPS', 50)::text)")" "$all_before"
  out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "applies again after the rollback" || bad "reapply: $(echo "$out" | grep -m1 ERROR)"
else
  bad "the rollback checks (the file didn't apply)"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
