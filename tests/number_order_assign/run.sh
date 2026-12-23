#!/usr/bin/env bash
# sql/zella_number_order_assign.sql (owner, 14 Dec 2026: a number bought for a business is assigned to it, nothing done
# by hand) on an ISOLATED copy of production's structure (never production; QA-1). No provider is called: the order is
# walked through its database steps only. Checks: before, a finished purchase leaves the number unassigned (the gap);
# after, finishing or resolving a purchase assigns it to the order's business in the same transaction, audited; a
# purchase with no business, a failure and a release assign nothing; an assignment the database refuses (business
# closed) never undoes the purchase: the order keeps completed, records why and raises one platform alert; applies
# twice; the rollback is exact, refuses a changed step, and keeps the recorded columns' data; a changed function stops the file.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-znoa_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-znoa_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
# sql/zella_number_order_assign.sql is applied (sql/MANIFEST): the copy is production just before it, so the file still
# applies, rolls back and applies again here; no later file is in it.
# NOW=1: the behaviour checks only, on production now plus every pending file (the state after the next deploy)
if [ -n "${NOW:-}" ]; then zclaim_build > /dev/null && "$REPO/tests/lib/pending_until.sh" "$DB" --all; else zclaim_build --until zella_number_order_assign > /dev/null; fi \
  || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_number_order_assign.sql"; RB="$REPO/sql/rollback/zella_number_order_assign_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
m5() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
OWNER=e3000000-0000-4000-8000-000000000001; OWNER2=e3000000-0000-4000-8000-000000000002
BIZ=e3000000-0000-4000-8000-0000000000b1; SHUT=e3000000-0000-4000-8000-0000000000b2
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@assign.test', now()), ('$OWNER2', 'owner2@assign.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OWNER2', 'zella_owner') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
     ('$BIZ', 'Assign Test Business', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago'),
     ('$SHUT', 'Closed Test Business', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago');
   update public.platform_settings set value = 'true'::jsonb where key = 'number_orders_enabled'" > /dev/null 2>&1 || { echo "FAIL fixtures $(q "select 1" 2>&1)"; ZCLAIM_STATUS=1; exit 1; }
F0=$(m5 'zella_number_order_finish(uuid,uuid,text,text,text,text,text)'); R0=$(m5 'zella_number_order_resolve(uuid,uuid,text,text,text,text)')
# a purchase walked to placing: asked by OWNER, approved and placed by OWNER2; prints the order id
placing() { local k; k=$(printf 'f3000000-0000-4000-8000-%012d' "${1//[!0-9]/}")
  local id; id=$(srv "select public.zella_number_order_request('$OWNER', '${3:-purchase}', '$1', ${2:-null}, null, 'Test order', '$k') ->> 'id'")
  srv "select public.zella_number_order_decide('$OWNER2', '$id', true, 'Looks right')" > /dev/null
  srv "select public.zella_number_order_claim('$OWNER2', '$id')" > /dev/null; echo "$id"; }
finish() { srv "select public.zella_number_order_finish('$OWNER2', '$1', '${2:-completed}', 'tx-order', 'tx-number', ${3:-"'vapi-$1'"}, null) ->> 'status'"; }
assigned() { q "select coalesce(string_agg(business_id::text, ','), '') from public.business_phone_numbers where e164 = '$1'"; }

if [ -z "${NOW:-}" ]; then
# before: the gap
o=$(placing '+15550190001' "'$BIZ'"); s=$(finish "$o")
[ "$s|$(assigned '+15550190001')" = "completed|" ] && ok "before: a bought number stays unassigned (the gap)" || bad "before $s $(assigned '+15550190001')"

"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies, and applies again" || bad "apply $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | tail -1)"
fi
F1=$(m5 'zella_number_order_finish(uuid,uuid,text,text,text,text,text)')

o=$(placing '+15550190002' "'$BIZ'"); s=$(finish "$o")
[ "$s|$(assigned '+15550190002')" = "completed|$BIZ" ] && ok "a finished purchase is assigned to its business at once" || bad "assign $s $(assigned '+15550190002')"
[ "$(q "select vapi_phone_number_id || '|' || status from public.business_phone_numbers where e164 = '+15550190002'")" = "vapi-$o|active" ] && ok "with the Vapi id the order recorded, active" || bad "number row $(q "select vapi_phone_number_id, status from public.business_phone_numbers where e164 = '+15550190002'")"
[ "$(q "select (assigned_number_id is not null)::text || '|' || coalesce(assign_error, '') from public.number_orders where id = '$o'")" = "true|" ] && ok "the order records the number it assigned" || bad "order record"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned' and business_id = '$BIZ' and new_data::text like '%+15550190002%'")" = 1 ] && ok "the assignment is audited on the business, once" || bad "audit"

# since 15 Dec 2026 a business with an active main number is approved for another only as a replacement
# (tests/number_orders_per_business/run.sh): the number it just got is paused, so each purchase below is a first one
[ -z "${NOW:-}" ] || q "update public.business_phone_numbers set status = 'paused' where business_id = '$BIZ'" > /dev/null
o=$(placing '+15550190003'); s=$(finish "$o")
[ "$s|$(assigned '+15550190003')" = "completed|" ] && ok "a purchase for no business assigns nothing" || bad "no business $s"
o=$(placing '+15550190004' "'$BIZ'"); s=$(finish "$o" failed)
[ "$s|$(assigned '+15550190004')" = "failed|" ] && ok "a failed purchase assigns nothing" || bad "failed $s"
o=$(placing '+15550190009' "'$BIZ'" release); s=$(finish "$o")
[ "$s|$(assigned '+15550190009')|$(q "select coalesce(assigned_number_id::text, 'none') from public.number_orders where id = '$o'")" = "completed||none" ] \
  && ok "a completed release assigns nothing" || bad "release $s $(assigned '+15550190009')"

# needs_check, then a person records it completed: assigned then
o=$(placing '+15550190005' "'$BIZ'"); finish "$o" needs_check > /dev/null
s=$(srv "select public.zella_number_order_resolve('$OWNER2', '$o', 'completed', 'Checked the Telnyx dashboard', 'tx-number', 'vapi-checked') ->> 'status'")
[ "$s|$(assigned '+15550190005')" = "completed|$BIZ" ] && ok "a purchase recorded completed after a check is assigned too" || bad "resolve $s $(assigned '+15550190005')"

# the business closed meanwhile: the purchase stands, the reason is recorded, one alert
o=$(placing '+15550190006' "'$SHUT'"); q "update public.businesses set cancelled_at = now(), is_active = false where id = '$SHUT'" > /dev/null
s=$(finish "$o")
[ "$s|$(assigned '+15550190006')" = "completed|" ] && ok "an assignment the database refuses never undoes the purchase" || bad "refused $s $(assigned '+15550190006')"
[ "$(q "select (assign_error is not null)::text from public.number_orders where id = '$o'")" = "true" ] && ok "the order records why it wasn't assigned" || bad "assign_error"
[ "$(q "select count(*) from public.platform_alerts where kind = 'number_assign_failed' and business_id = '$SHUT'")" = 1 ] && ok "one platform alert says it needs a person" || bad "alert $(q "select count(*) from public.platform_alerts where kind = 'number_assign_failed'")"

# signed in people can't call the new function
v=$("${P[@]}" -d "$DB" -c "set role authenticated" -c "select public.zella_number_order_assign_bought('$OWNER2', '$o')" 2>&1 | tail -1)
[[ "$v" == *"permission denied"* ]] && ok "signed in people can't call the assignment step" || bad "grant $v"

if [ -z "${NOW:-}" ]; then
# rollback refuses a changed assignment step (its drift is never dropped silently)
q "create or replace function public.zella_number_order_assign_bought(p_actor uuid, p_id uuid) returns void language plpgsql security definer set search_path to 'public' as \$\$ begin null; end \$\$" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *ROLLBACK_DRIFT* ]] && [ "$(m5 'zella_number_order_finish(uuid,uuid,text,text,text,text,text)')" = "$F1" ] \
  && ok "the rollback refuses a changed assignment step; nothing rolled back" || bad "rb helper drift $v"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 || q "drop function public.zella_number_order_assign_bought(uuid, uuid)" > /dev/null
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1
# rollback: exact functions, recorded data kept
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 \
  && [ "$(m5 'zella_number_order_finish(uuid,uuid,text,text,text,text,text)')|$(m5 'zella_number_order_resolve(uuid,uuid,text,text,text,text)')" = "$F0|$R0" ] \
  && ok "rolls back twice: both functions exactly production's" || bad "rollback"
[ "$(q "select to_regprocedure('public.zella_number_order_assign_bought(uuid,uuid)') is null")|$(q "select count(*) from public.number_orders where assigned_number_id is not null")" = "t|2" ] \
  && ok "the step is gone; the orders keep what was recorded (DB-4)" || bad "rb data"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(m5 'zella_number_order_finish(uuid,uuid,text,text,text,text,text)')" = "$F1" ] && ok "applies again after the rollback" || bad "reapply"

# a changed function stops the file
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1
q "create or replace function public.zella_number_order_finish(p_actor uuid, p_id uuid, p_outcome text, p_order_id text, p_number_id text, p_vapi_id text, p_error text) returns jsonb language sql as \$\$ select null::jsonb \$\$" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && [ "$(q "select to_regprocedure('public.zella_number_order_assign_bought(uuid,uuid)') is null")" = t ] && ok "a changed function stops the file; nothing changes" || bad "mismatch $v"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
