#!/usr/bin/env bash
# sql/zella_number_orders_per_business.sql (owner, 14 Dec 2026) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4): made up numbers, nothing calls a provider (no edge function runs here).
# Checks:
#   - before the file (these must fail): a business's open purchase drops out of the 50 newest orders once 50 newer
#     orders exist for other businesses; the list can't be asked for one business; a second open main purchase for a
#     business is accepted; a purchase beyond the plan's number allowance is accepted;
#   - the list: with a business only its orders, newest first, however many newer orders others have; without one exactly
#     as before (the 50 newest, at most 200 with 230 orders there); each row says what the purchase is for;
#   - one open main purchase per business (BUSINESS_MAIN_ORDER_OPEN), also at approval and at the claim for two that were
#     open before the file (only one is approved and bought); an add-on number and a location number can be
#     ordered alongside it; a rejected or cancelled one doesn't block; another business is unaffected; the old seven
#     argument call still works (a main purchase); existing purchases are classified once (main, extra, location);
#   - a request key used again for another purpose, business, reason or (a release) Vapi number id is refused (KEY_REUSED);
#     the same request repeats, its reason and id compared as stored (trimmed); also when two arrive at the same moment;
#   - a main purchase is approved and bought only while the business has no active main number, unless it is a
#     replacement with a reason of 5 to 300 characters (BUSINESS_HAS_MAIN_NUMBER, REPLACEMENT_REASON_REQUIRED,
#     REPLACEMENT_MAIN_ONLY); zella_business_has_main_number is the panel's rule;
#   - from the claim until it completes or fails, a purchase holds its slot against a hand assignment (zella_number_orders_reserved);
#   - the plan's allowance (plan plus add-ons): within it fine; at it refused when asked; a limit lowered between asking
#     and approving refused at approval, and between approving and buying refused at the claim (nothing is placed);
#     add-on numbers fit once the add-on counts; a business with no subscription is not limited;
#   - only an admin with businesses.view reads the list; signed in users and the public can't call these functions;
#   - applies twice; the rollback refuses at repeatable read, on a function changed or dropped since and on the trigger
#     replaced, switched off or dropped since, restores every
#     definition, grant, the column and the constraint exactly, keeps every order row, and runs twice; applies again.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-znpb_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-znpb_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
# sql/zella_number_orders_per_business.sql is applied (sql/MANIFEST): the copy is production just before it, so the file
# still applies, rolls back and applies again here; no later file is in it.
# NOW=1: the behaviour checks only, for the state after the next deploy: production now, the test's orders, then every
# pending file (tests/lib/pending_until.sh) in the place of this file. The list must answer as production's does before.
if [ -n "${NOW:-}" ]; then zclaim_build > /dev/null; else zclaim_build --until zella_number_orders_per_business > /dev/null; fi \
  || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_number_orders_per_business.sql"; RB="$REPO/sql/rollback/zella_number_orders_per_business_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1 | sed 's/^ERROR:  //'; }
# a signed in admin with a two step sign in (aal2) reading an expression
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
SIGS="'public.zella_number_orders_list(uuid,integer)', 'public.zella_number_orders_list(uuid,integer,uuid)',
  'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)', 'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text)',
  'public.zella_number_order_decide(uuid,uuid,boolean,text)', 'public.zella_number_order_claim(uuid,uuid)', 'public.zella_number_order_fits(uuid,uuid)',
  'public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'public.zella_location_number_order(uuid,text,text,uuid)',
  'public.zella_number_orders_reserved_trg()', 'public.zella_business_has_main_number(uuid)'"
# every definition and grant this file touches ('absent' when a function doesn't exist), the column, the constraint and
# the trigger
defs() { q "select md5(string_agg(s || ':' || coalesce(md5(pg_get_functiondef(to_regprocedure(s))) || ':' || coalesce((select proacl::text from pg_proc where oid = to_regprocedure(s)), 'default'), 'absent'), '|' order by s))
  || ':' || (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'number_orders' and column_name = 'purpose')
  || ':' || (select count(*) from pg_constraint where conrelid = 'public.number_orders'::regclass and conname = 'number_orders_purpose_check')
  || ':' || (select coalesce(string_agg(column_name || ' ' || data_type || ' ' || coalesce(column_default, '') || ' ' || is_nullable, ',' order by column_name), '') from information_schema.columns
             where table_schema = 'public' and table_name = 'number_orders' and column_name in ('replacement', 'replacement_reason'))
  || ':' || (select count(*) from pg_constraint where conrelid = 'public.number_orders'::regclass and conname = 'number_orders_replacement_check')
  || ':' || coalesce((select md5(pg_get_triggerdef(oid)) || tgenabled::text from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_number_orders_reserved'), 'no trigger')
  from unnest(array[$SIGS]) s"; }

OWNER=e9200000-0000-4000-8000-000000000001; OPS=e9200000-0000-4000-8000-000000000002; SUPPORT=e9200000-0000-4000-8000-000000000003
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@orders.test', now()), ('$OPS', 'ops@orders.test', now()), ('$SUPPORT', 'support@orders.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations'), ('$SUPPORT', 'support_admin') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view'), ('platform_operations', 'telephony.manage') on conflict do nothing;
   delete from public.platform_role_permissions where role = 'support_admin' and permission = 'businesses.view'" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
biz() { q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('$1', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago') returning id" | head -1; }
A=$(biz "Alpha Salon"); B=$(biz "Bravo Salon"); C=$(biz "Charlie Salon"); E=$(biz "Echo Salon"); L=$(biz "Lima Salon")
key() { cat /proc/sys/kernel/random/uuid; }
# a purchase through the seven argument call every caller uses today (main, after the file)
req() { srv "select public.zella_number_order_request('$OPS', 'purchase', '$2', '$1', null, 'New business number', '$(key)') ->> 'id'"; }
reqp() { srv "select public.zella_number_order_request('$OPS', 'purchase', '$2', '$1', null, 'Test order', '$(key)', '$3') ->> 'id'"; }
# a replacement of the main number (owner, 15 Dec 2026): business, number, its reason as SQL, purpose, kind, key
reqr() { srv "select public.zella_number_order_request('$OPS', '${5:-purchase}', '$2', '$1', null, 'Replacing the number', '${6:-$(key)}', '${4:-main}', true, $3) ->> 'id'"; }
st() { q "select status from public.number_orders where id = '$1'"; }
purpose() { q "select coalesce(purpose, 'none') from public.number_orders where id = '$1'"; }
plan() { # business, version, phone numbers on the plan (the owner's price list v11)
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
     values ('$1', $2, 'apex', 'monthly', 10000, 600, 800, 2500, 5, $3, 3, array['en'], 'test-$1-$2', 'test', 'v11')" > /dev/null || bad "plan $2"; }

# Alpha asks for its number first; then 230 newer orders for Bravo and Charlie (made up numbers, never bought)
OA=$(req "$A" "+15125550401")
[[ "$OA" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL Alpha's order: $OA"; ZCLAIM_STATUS=1; exit 1; }
q "update public.number_orders set created_at = now() - interval '2 hours' where id = '$OA'" > /dev/null
q "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason, status, created_at)
   select 'purchase', '+1512556' || lpad(g::text, 4, '0'), case when g % 2 = 0 then '$B'::uuid else '$C'::uuid end, gen_random_uuid(), '$OPS',
          'New business number', case when g % 3 = 0 then 'rejected' else 'requested' end, now() - interval '1 hour' + g * interval '1 second'
     from generate_series(1, 230) g" > /dev/null || bad "other businesses' orders"
OB=$(q "select id from public.number_orders where business_id = '$B' order by created_at desc limit 1")
# existing purchases of each kind, for the one time classification: an add-on's, a linked location's, one a location
# asked for earlier (named only by its audit row), and a release
mkold() { q "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason, status, created_at)
  values ('$1', '$2', '$E', gen_random_uuid(), '$OPS', '$3', 'rejected', now() - interval '3 hours') returning id" | head -1; }
OX=$(mkold purchase "+15125550501" "Extra phone number add on"); OLK=$(mkold purchase "+15125550502" "Lakeside number")
OLA=$(mkold purchase "+15125550503" "Pier number"); OREL=$(mkold release "+15125550504" "Not needed"); OMN=$(mkold purchase "+15125550505" "New business number")
LE=$(q "insert into public.locations (business_id, name) values ('$E', 'Lakeside') returning id" | head -1)
q "insert into public.location_number_choices (business_id, location_id, mode, status, e164, number_order_id, chosen_by) values ('$E', '$LE', 'new', 'ordered', '+15125550502', '$OLK', '$OPS');
   insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data) values ('$E', '$OPS', 'location.number_ordered', 'location', '$LE', jsonb_build_object('number_order_id', '$OLA'))" > /dev/null || bad "old location orders"
ids() { srv "select coalesce(string_agg(o ->> 'id', ',' order by ord), '') from jsonb_array_elements(public.zella_number_orders_list($1)) with ordinality x(o, ord)"; }
has() { case ",$1," in *",$2,"*) echo yes;; *) echo no;; esac; }
# Lima: a subscription and a plan with 2 numbers, one of them active already
q "insert into public.subscriptions (business_id, status) values ('$L', 'active')" > /dev/null || bad "subscription"
plan "$L" 1 2
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$L', '+15125550600', 'active')" > /dev/null || bad "Lima's number"

# Delta and Foxtrot: two main purchases each, both open before the file (it keeps them; only a new one is refused).
# Delta's are asked for, Foxtrot's approved already; Golf has an open main one beside an extra one
D=$(biz "Delta Salon"); F=$(biz "Foxtrot Salon"); GB=$(biz "Golf Salon")
mkopen() { q "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason, status, decided_by, decided_at, created_at)
  values ('purchase', '$2', '$1', gen_random_uuid(), '$OPS', '$3', '$4', case when '$4' = 'approved' then '$OWNER'::uuid end,
          case when '$4' = 'approved' then now() end, now() - interval '3 hours') returning id" | head -1; }
OD1=$(mkopen "$D" "+15125550901" "New business number" requested); OD2=$(mkopen "$D" "+15125550902" "New business number" requested)
OF1=$(mkopen "$F" "+15125550903" "New business number" approved); OF2=$(mkopen "$F" "+15125550904" "New business number" approved)
OGM=$(mkopen "$GB" "+15125550905" "New business number" requested); OGX=$(mkopen "$GB" "+15125550906" "Extra phone number add on" approved)
if [ -z "${NOW:-}" ]; then
# ---- before the file (the gaps: these must fail)
before=0
[ "$(has "$(ids "'$OPS', 50")" "$OA")" = yes ] || before=$((before + 1))
[ "$(has "$(ids "'$OPS', 50, '$A'")" "$OA")" = yes ] || before=$((before + 1))
G1=$(req "$A" "+15125550402"); [ "$G1" = BUSINESS_MAIN_ORDER_OPEN ] || before=$((before + 1))
G2=$(req "$L" "+15125550601"); G3=$(req "$L" "+15125550602"); [ "$G3" = PHONE_NUMBER_LIMIT_REACHED ] || before=$((before + 1))
[ "$before" = 4 ] && ok "before the file: the open purchase drops out of the list, no list per business, a second main purchase and one beyond the plan are accepted (the gaps)" \
  || bad "before ($before of 4 failed)"
q "delete from public.number_orders where id in (select id from public.number_orders where e164 in ('+15125550402', '+15125550601', '+15125550602'))" > /dev/null
else   # what the file did once for the purchases already there: a purpose for each
  q "update public.number_orders set purpose = case when id in ('$OX', '$OGX') then 'extra' when id in ('$OLK', '$OLA') then 'location' else 'main' end where kind = 'purchase'" > /dev/null || bad "purposes"
fi
base=$(defs); rows_before=$(q "select count(*) from public.number_orders")
# (production's list has the purpose since this file; the signup number worker's file adds which orders were automatic)
all_before=$(srv "select md5(public.zella_number_orders_list('$OPS', 50)::text)"); extra_keys="'purpose'"
[ -n "${NOW:-}" ] && { all_before=$(srv "select md5(jsonb_agg(o - 'purpose' order by ord)::text) from jsonb_array_elements(public.zella_number_orders_list('$OPS', 50)) with ordinality x(o, ord)"); extra_keys="'purpose' - 'automatic'"; }

# ---- apply twice
applied=1
if [ -n "${NOW:-}" ]; then
  "$REPO/tests/lib/pending_until.sh" "$DB" --all && ok "every pending file applies" || { bad "the pending files"; applied=0; }
else
out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && ok "the file applies" || { bad "apply: $(echo "$out" | grep -m1 -E 'ERROR|No such file')"; applied=0; }
d1=$(defs); out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "the file applies again, changing nothing" || bad "second apply: $(echo "$out" | grep -m1 -E 'ERROR|No such file')"
fi
chk "only the new list and request remain (no second overloads)" \
  "$(q "select string_agg(oid::regprocedure::text, ',' order by proname) from pg_proc where proname in ('zella_number_orders_list', 'zella_number_order_request') and pronamespace = 'public'::regnamespace")" \
  "zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text),zella_number_orders_list(uuid,integer,uuid)"

# ---- existing purchases classified once
chk "existing purchases: Alpha's is main, the add-on's extra, a linked or audited location's location, a release none" \
  "$(purpose "$OA")/$(purpose "$OMN")/$(purpose "$OX")/$(purpose "$OLK")/$(purpose "$OLA")/$(purpose "$OREL")" "main/main/extra/location/location/none"
chk "every other existing purchase is main" "$(q "select count(*) from public.number_orders where kind = 'purchase' and purpose is null")" 0

# ---- one business's list
a=$(ids "'$OPS', 50, '$A'")
chk "Alpha's list holds its open purchase, even with 230 newer orders elsewhere" "$a" "$OA"
b=$(ids "'$OPS', 200, '$B'")
chk "Bravo's list holds only Bravo's 115 orders" "$(srv "select count(*) from public.number_orders where id = any(string_to_array('$b', ',')::uuid[]) and business_id = '$B'")/$(echo "$b" | tr ',' '\n' | grep -c .)" "115/115"
chk "newest first" "${b%%,*}" "$OB"
chk "the limit still applies to one business" "$(ids "'$OPS', 5, '$B'" | tr ',' '\n' | grep -c .)" 5
Z=$(biz "Zulu Salon")
chk "a business with no orders: an empty list" "$(srv "select public.zella_number_orders_list('$OPS', 50, '$Z')::text")" "[]"
chk "a business that doesn't exist: refused, not an empty list (CodeAnt on #832)" "$(srv "select public.zella_number_orders_list('$OPS', 50, gen_random_uuid())::text")" BUSINESS_NOT_FOUND
chk "the business's own fields as before, and what it is for" \
  "$(srv "select (o ->> 'status') || '/' || (o ->> 'business_name') || '/' || (o ->> 'can_decide') || '/' || (o ->> 'purpose') from jsonb_array_elements(public.zella_number_orders_list('$OWNER', 50, '$A')) o")" "requested/Alpha Salon/true/main"

# ---- no business: as before
chk "without a business: the same 50 newest orders as before the file (with what each is for)" \
  "$(srv "select md5(jsonb_agg(o - $extra_keys order by ord)::text) from jsonb_array_elements(public.zella_number_orders_list('$OPS', 50)) with ordinality x(o, ord)")" "$all_before"
chk "a null business is the same as none" "$(srv "select md5(public.zella_number_orders_list('$OPS', 50, null)::text) = md5(public.zella_number_orders_list('$OPS', 50)::text)")" t
chk "without a business Alpha's order is still not among the 50 newest (unchanged)" "$(has "$(ids "'$OPS', 50")" "$OA")" no
chk "the default limit is still 50" "$(srv "select jsonb_array_length(public.zella_number_orders_list('$OPS'))")" 50
chk "at most 200, with more than 200 orders there" "$(srv "select (select count(*) from public.number_orders) > 200 and jsonb_array_length(public.zella_number_orders_list('$OPS', 1000)) = 200")" t
chk "named arguments, as the edge function sends them" "$(srv "select jsonb_array_length(public.zella_number_orders_list(p_actor => '$OPS', p_limit => 50, p_business => '$A'))")" 1

# ---- one open main purchase per business; extra and location numbers alongside it
chk "a second main purchase for Alpha while its first is open: refused" "$(req "$A" "+15125550402")" BUSINESS_MAIN_ORDER_OPEN
chk "and asked with main named: refused too" "$(reqp "$A" "+15125550402" main)" BUSINESS_MAIN_ORDER_OPEN
OXA=$(srv "select (public.zella_addons_request_numbers('$OPS', '$A', '[\"+15125550403\"]'::jsonb, 'save-1') -> 0) ->> 'id'")
chk "an extra number through the add-on, while the main one is open: asked, marked extra" "$(st "$OXA")/$(purpose "$OXA")" "requested/extra"
LA=$(q "insert into public.locations (business_id, name) values ('$A', 'Uptown') returning id" | head -1)
q "insert into public.location_number_choices (business_id, location_id, mode, status, chosen_by) values ('$A', '$LA', 'new', 'waiting_for_order', '$OPS')" > /dev/null || bad "Uptown's choice"
OLO=$(as "$OPS" "public.zella_location_number_order('$LA', '+15125550404', 'Uptown number', gen_random_uuid()) ->> 'number_order_id'")
chk "a location's own number, while the main one is open: asked, marked location" "$(st "$OLO")/$(purpose "$OLO")" "requested/location"
chk "a second extra number alongside: fine" "$(purpose "$(reqp "$A" "+15125550405" extra)")" extra
chk "anything else as what it is for: refused" "$(reqp "$A" "+15125550406" spare)" INVALID_PURPOSE
chk "another business is unaffected: Echo asks for its main number (the seven argument call)" "$(purpose "$(req "$E" "+15125550407")")" main
chk "a release has no purpose" "$(srv "select coalesce(public.zella_number_order_request('$OPS', 'release', '+15125550408', '$A', null, 'Not needed', '$(key)') ->> 'purpose', 'none')")" none
srv "select public.zella_number_order_decide('$OWNER', '$OA', false, 'Wrong area code')" > /dev/null
OA2=$(req "$A" "+15125550409")
chk "a rejected main one doesn't block: a new main purchase is asked" "$(st "$OA2")/$(purpose "$OA2")" "requested/main"
srv "select public.zella_number_order_cancel('$OPS', '$OA2', 'Picked the wrong one')" > /dev/null
chk "a cancelled one doesn't block either" "$(purpose "$(req "$A" "+15125550410")")" main
chk "the same key again returns the same order (a retry), never a refusal" \
  "$(K=$(key); srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550411', '$E', null, 'Second line', '$K', 'extra') ->> 'id'" > /dev/null; srv "select (public.zella_number_order_request('$OPS', 'purchase', '+15125550411', '$E', null, 'Second line', '$K', 'extra') ->> 'repeated')")" true
# a reused key must be the same request: one for another purpose or another business is refused, never answered with the
# old order as if the new one was made (CodeAnt on #832)
KX=$(key); srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550419', '$C', null, 'Second line', '$KX', 'extra') ->> 'id'" > /dev/null
chk "the same key for another purpose (location): refused" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550419', '$C', null, 'Second line', '$KX', 'location') ->> 'id'")" KEY_REUSED
chk "the same key for another purpose (main, the default): refused" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550419', '$C', null, 'Second line', '$KX') ->> 'id'")" KEY_REUSED
chk "the same key for another business: refused" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550419', '$B', null, 'Second line', '$KX', 'extra') ->> 'id'")" KEY_REUSED
chk "the same key and the same request: still the same order" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550419', '$C', null, 'Second line', '$KX', 'extra') ->> 'repeated'")" true
chk "the same key with another reason: refused" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550419', '$C', null, 'Third line', '$KX', 'extra') ->> 'id'")" KEY_REUSED
chk "the same key with the same reason in other spacing (stored trimmed): still the same order" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550419', '$C', null, '  Second line ', '$KX', 'extra') ->> 'repeated'")" true
KR=$(key); srv "select public.zella_number_order_request('$OPS', 'release', '+15125550418', '$C', 'vapi-test-1', 'Not needed', '$KR') ->> 'id'" > /dev/null
chk "a release's key with another Vapi number id: refused" \
  "$(srv "select public.zella_number_order_request('$OPS', 'release', '+15125550418', '$C', 'vapi-test-2', 'Not needed', '$KR') ->> 'id'")" KEY_REUSED
chk "a release's key without its Vapi number id: refused" \
  "$(srv "select public.zella_number_order_request('$OPS', 'release', '+15125550418', '$C', null, 'Not needed', '$KR') ->> 'id'")" KEY_REUSED
chk "a release's key with another reason: refused" \
  "$(srv "select public.zella_number_order_request('$OPS', 'release', '+15125550418', '$C', 'vapi-test-1', 'Moved away', '$KR') ->> 'id'")" KEY_REUSED
chk "a release's key and the same request: still the same order" \
  "$(srv "select public.zella_number_order_request('$OPS', 'release', '+15125550418', '$C', ' vapi-test-1 ', 'Not needed', '$KR') ->> 'repeated'")" true

# ---- two main purchases open before the file: only one is approved and bought (CodeAnt on #832)
decide() { srv "select public.zella_number_order_decide('$OWNER', '$1', true, 'Checked') ->> 'status'"; }
claim() { srv "select public.zella_number_order_claim('$OWNER', '$1') ->> 'status'"; }
chk "Delta's two old main purchases are both main" "$(purpose "$OD1")/$(purpose "$OD2")" main/main
chk "the first is approved" "$(decide "$OD1")" approved
chk "the second, while the first is approved: refused" "$(decide "$OD2")" BUSINESS_MAIN_ORDER_OPEN
q "update public.number_orders set status = 'completed' where id = '$OD1'" > /dev/null
chk "the second, while the first is bought and its number not in Zella Voice yet: refused" "$(decide "$OD2")" BUSINESS_MAIN_ORDER_OPEN
chk "the second is still asked for (nothing changed)" "$(st "$OD2")" requested
q "update public.number_orders set status = 'failed' where id = '$OD1'" > /dev/null
chk "once the first failed, the second can be approved" "$(decide "$OD2")" approved
chk "Foxtrot's two old main purchases, both approved before the file: the first is bought" "$(claim "$OF1")" placing
chk "the second, while the first is being bought: refused before anything is sent" "$(claim "$OF2")/$(st "$OF2")" BUSINESS_MAIN_ORDER_OPEN/approved
chk "an approved extra number doesn't block the main one's approval" "$(purpose "$OGX")/$(decide "$OGM")" extra/approved
chk "and the main one doesn't block the extra one being bought" "$(claim "$OGX")" placing

# ---- the plan's number allowance (Lima: a plan with 2 numbers, 1 active)
# Lima has its own main number already, so its new main number is asked for as a replacement (owner, 15 Dec 2026)
OLm=$(reqr "$L" "+15125550601" "'Moving to a local number'")
chk "within the allowance (1 active + this one = 2): asked" "$(st "$OLm")" requested
chk "at the allowance (1 active + 1 open + 1 = 3 of 2): refused when asked" "$(reqp "$L" "+15125550602" location)" PHONE_NUMBER_LIMIT_REACHED
chk "an extra number before the add-on counts: refused" "$(srv "select public.zella_addons_request_numbers('$OPS', '$L', '[\"+15125550603\"]'::jsonb, 'save-1')")" PHONE_NUMBER_LIMIT_REACHED
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at) values ('$L', 'v11', 'extra_phone_number', 1, 'active', now() - interval '1 day')" > /dev/null || bad "Lima's add-on"
OLx=$(srv "select (public.zella_addons_request_numbers('$OPS', '$L', '[\"+15125550603\"]'::jsonb, 'save-2') -> 0) ->> 'id'")
chk "once the add-on counts (2 + 1 = 3): the extra number is asked" "$(st "$OLx")/$(purpose "$OLx")" "requested/extra"
chk "approved within the allowance" "$(srv "select public.zella_number_order_decide('$OWNER', '$OLm', true, 'Checked') ->> 'status'")" approved
plan "$L" 2 1
chk "the plan lowered after approval (1 + 1 = 2): refused just before buying, nothing placed" "$(srv "select public.zella_number_order_claim('$OWNER', '$OLm')")/$(st "$OLm")" "PHONE_NUMBER_LIMIT_REACHED/approved"
chk "the plan lowered before approval: refused at approval, still waiting" "$(srv "select public.zella_number_order_decide('$OWNER', '$OLx', true, 'Checked')")/$(st "$OLx")" "PHONE_NUMBER_LIMIT_REACHED/requested"
chk "rejecting is never refused" "$(srv "select public.zella_number_order_decide('$OWNER', '$OLx', false, 'Over the plan') ->> 'status'")" rejected
chk "with the extra one closed it fits again (1 active + this one = 2): placed" "$(srv "select public.zella_number_order_claim('$OWNER', '$OLm') ->> 'status'")" placing
chk "an order whose number is there but not active yet still counts (1 active + it + 1 = 3 of 2)" \
  "$(q "insert into public.business_phone_numbers (business_id, e164, status) values ('$L', '+15125550601', 'paused'); select public.zella_number_order_fits('$L', null)")" f
q "update public.business_phone_numbers set status = 'paused' where e164 = '+15125550600'; update public.business_phone_numbers set status = 'active' where e164 = '+15125550601'" > /dev/null
chk "an order whose number is active is not counted twice (1 active, room for 1)" "$(q "select public.zella_number_order_fits('$L', null)")" t
chk "no subscription (in setup): not limited, as before" "$(q "select public.zella_number_order_fits('$A', null)")" t

# CodeAnt on #832: a purchase bought at Telnyx (completed) but whose number isn't in Zella Voice yet still counts
K=$(biz "Kilo Salon"); q "insert into public.subscriptions (business_id, status) values ('$K', 'active')" > /dev/null; plan "$K" 1 1
OK1=$(req "$K" "+15125550701")
q "update public.number_orders set status = 'completed' where id = '$OK1'" > /dev/null
chk "bought but not added yet (1 of 1): another purchase is refused when asked" "$(reqp "$K" "+15125550702" extra)" PHONE_NUMBER_LIMIT_REACHED
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$K', '+15125550701', 'active')" > /dev/null || bad "Kilo's number"
chk "once its number is active it counts once, as the active number (still 1 of 1)" "$(q "select public.zella_number_order_fits('$K', null)")" f
plan "$K" 2 2
chk "and not twice (1 of 2: room for one more)" "$(q "select public.zella_number_order_fits('$K', null)")" t
plan "$K" 3 1
q "delete from public.business_phone_numbers where e164 = '+15125550701'" > /dev/null
chk "a number released after it was bought is settled: the purchase no longer counts (0 of 1)" "$(q "select public.zella_number_order_fits('$K', null)")" t
OK3=$(req "$K" "+15125550703"); q "update public.number_orders set status = 'completed' where id = '$OK3'" > /dev/null
chk "a completed purchase in another business's numbers is settled too" \
  "$(q "insert into public.business_phone_numbers (business_id, e164, status) values ('$E', '+15125550703', 'paused'); select public.zella_number_order_fits('$K', null)")" t

# CodeAnt on #832: a request and a placing wait for the business's capacity lock, the one a number made active takes
# (zella_number_capacity_lock), so an activation can't take the last slot between the check and the order
hold() { "${P[@]}" -d "$DB" -c "select pg_advisory_lock(hashtextextended('zella_phone_capacity:$1', 0))" -c "select pg_sleep(4)" > /dev/null 2>&1 & HOLD=$!; sleep 1; }
hold "$K"
chk "a request waits while an activation holds the business's capacity lock" \
  "$("${P[@]}" -d "$DB" -c "set lock_timeout = '300ms'" -c "select public.zella_number_order_request('$OPS', 'purchase', '+15125550704', '$K', null, 'Test order', gen_random_uuid(), 'extra')" 2>&1 | grep -o 'lock timeout' | head -1)" "lock timeout"
wait "$HOLD"
OK5=$(reqp "$K" "+15125550705" extra); srv "select public.zella_number_order_decide('$OWNER', '$OK5', true, 'Checked')" > /dev/null
hold "$K"
chk "and so does placing it (the claim)" \
  "$("${P[@]}" -d "$DB" -c "set lock_timeout = '300ms'" -c "select public.zella_number_order_claim('$OWNER', '$OK5')" 2>&1 | grep -o 'lock timeout' | head -1)" "lock timeout"
wait "$HOLD"

# CodeAnt on #832: what the request reads about the number is read after its locks, so an assignment or another order
# that commits while it waits is seen (another session holds them for 3 seconds in one transaction)
inflight() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1; select pg_sleep(3)" > /dev/null 2>&1 & HOLD=$!; sleep 1; }
inflight "insert into public.business_phone_numbers (business_id, e164, status) values ('$E', '+15125550801', 'active')"
chk "a number assigned while the request waits: ALREADY_OURS, no order for it" "$(reqp "$A" "+15125550801" extra)/$(q "select count(*) from public.number_orders where e164 = '+15125550801'")" "ALREADY_OURS/0"
wait "$HOLD"
inflight "select public.zella_number_order_request('$OPS', 'purchase', '+15125550802', '$A', null, 'Test order', gen_random_uuid(), 'extra')"
chk "a number another order asks for while the request waits: ORDER_OPEN" "$(reqp "$E" "+15125550802" extra)" ORDER_OPEN
wait "$HOLD"

# CodeAnt on #832: two requests with one key at the same moment, for different numbers and no business (so no lock in
# common): the second
# misses both replay checks and its insert meets the first's key. Another session holds the first, uncommitted, for 3
# seconds; the second's insert waits for it and then must answer KEY_REUSED (or the repeat), never the unique key error
KC=$(key)
inflight "select public.zella_number_order_request('$OPS', 'purchase', '+15125550961', null, null, 'Spare number', '$KC', 'extra')"
chk "the same key at the same moment for another number: KEY_REUSED, not a unique key error" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550962', null, null, 'Spare number', '$KC', 'extra') ->> 'id'")" KEY_REUSED
wait "$HOLD"
chk "only the first was ordered" "$(q "select count(*) || '/' || min(e164) from public.number_orders where idempotency_key = '$KC'")" "1/+15125550961"
# the same request at the same moment, the competing row written directly (so the number's lock isn't held): the repeat
KD=$(key)
inflight "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason, purpose) values ('purchase', '+15125550963', '$C', '$KD', '$OPS', 'Second line', 'extra')"
chk "the same request at the same moment: the same order, repeated" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550963', '$C', null, 'Second line', '$KD', 'extra') ->> 'repeated'")" true
wait "$HOLD"
chk "still one order for that key" "$(q "select count(*) from public.number_orders where idempotency_key = '$KD'")" 1

# Owner, 15 Dec 2026 ("Do it as recommended"): a main number purchase is approved and bought only while the business
# has no active main number of its own, unless it is asked for as a replacement, with a reason of 5 to 300 characters
chk "a replacement without a reason: refused" "$(reqr "$GB" "+15125550971" null)" REPLACEMENT_REASON_REQUIRED
chk "a replacement with a reason under 5 characters (as stored, trimmed): refused" "$(reqr "$GB" "+15125550971" "'  Old '")" REPLACEMENT_REASON_REQUIRED
chk "a replacement with a reason over 300 characters: refused" "$(reqr "$GB" "+15125550971" "repeat('x', 301)")" REPLACEMENT_REASON_REQUIRED
chk "an extra number can't be a replacement" "$(reqr "$GB" "+15125550971" "'The old one is broken'" extra)" REPLACEMENT_MAIN_ONLY
chk "nor a release" "$(srv "select public.zella_number_order_request('$OPS', 'release', '+15125550971', '$GB', null, 'Not needed', '$(key)', 'main', true, 'The old one is broken') ->> 'id'")" REPLACEMENT_MAIN_ONLY
chk "no order was made by any of them" "$(q "select count(*) from public.number_orders where e164 = '+15125550971'")" 0
# India: an active number with no location, its own main number
IN=$(biz "India Salon")
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$IN', '+15125550970', 'active')" > /dev/null || bad "India's number"
OI1=$(req "$IN" "+15125550972")
chk "a second main number while the business has one: asked, but approving it is refused" \
  "$(st "$OI1")/$(decide "$OI1")/$(st "$OI1")" requested/BUSINESS_HAS_MAIN_NUMBER/requested
srv "select public.zella_number_order_cancel('$OPS', '$OI1', 'Should be a replacement')" > /dev/null
KI=$(key); OI2=$(reqr "$IN" "+15125550973" "'  The old number gets spam calls  '" main purchase "$KI")
chk "asked as a replacement, with its reason as stored (trimmed)" \
  "$(q "select replacement || '/' || replacement_reason from public.number_orders where id = '$OI2'")" "true/The old number gets spam calls"
chk "the same key without the replacement: KEY_REUSED" \
  "$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15125550973', '$IN', null, 'Replacing the number', '$KI') ->> 'id'")" KEY_REUSED
chk "the same key with another replacement reason: KEY_REUSED" "$(reqr "$IN" "+15125550973" "'Another reason given'" main purchase "$KI")" KEY_REUSED
chk "a replacement is approved and bought while the business has its number" "$(decide "$OI2")/$(claim "$OI2")" approved/placing
# Juliet: a main purchase approved before the business got a number by hand; buying it is refused
JU=$(biz "Juliet Salon"); OJ=$(req "$JU" "+15125550974")
chk "approved while the business has no number" "$(decide "$OJ")" approved
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$JU', '+15125550975', 'active')" > /dev/null || bad "Juliet's number"
chk "then a number assigned by hand: buying the main purchase is refused, nothing is sent" "$(claim "$OJ")/$(st "$OJ")" BUSINESS_HAS_MAIN_NUMBER/approved
# what counts as the business's main number: the panel's rule (no location or the main location, active, and not one an
# extra or location purchase bought)
KL=$(biz "Kilo Two Salon")
KLM=$(q "select public.zella_location_main('$KL')")
KLO=$(q "insert into public.locations (business_id, name) values ('$KL', 'Harbour') returning id" | head -1)
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$KL', '+15125550976', 'active', '$KLO'), ('$KL', '+15125550977', 'paused', '$KLM')" > /dev/null || bad "Kilo Two's numbers"
OX2=$(reqp "$KL" "+15125550978" extra); q "update public.number_orders set status = 'completed' where id = '$OX2'" > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$KL', '+15125550978', 'active', '$KLM')" > /dev/null || bad "Kilo Two's extra number"
chk "another location's active number, a paused main one and an extra number on the main location aren't its main number" \
  "$(q "select public.zella_business_has_main_number('$KL')")" f
OK2=$(req "$KL" "+15125550979")
chk "so its main purchase is approved" "$(decide "$OK2")" approved
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$KL', '+15125550980', 'active', '$KLM')" > /dev/null || bad "Kilo Two's main number"
chk "an active number on the main location is its main number" "$(q "select public.zella_business_has_main_number('$KL')")" t
chk "and one added with no location (India: the main location is filled in)" "$(q "select public.zella_business_has_main_number('$IN')")" t

# CodeAnt on #832: from the claim until the order completes or fails, the purchase holds its slot against a hand
# assignment too (Hotel: a plan with 3 numbers, 1 active, two purchases being bought)
H=$(biz "Hotel Salon"); q "insert into public.subscriptions (business_id, status) values ('$H', 'active')" > /dev/null; plan "$H" 1 3
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$H', '+15125550950', 'active')" > /dev/null || bad "Hotel's number"
assign() { local r; r=$(q "insert into public.business_phone_numbers (business_id, e164, status) values ('$1', '$2', '${3:-active}')"); [ -z "$r" ] && echo ok || echo "$r" | sed -n 's/^ERROR:  //p' | head -1; }
OH1=$(reqp "$H" "+15125550951" extra); srv "select public.zella_number_order_decide('$OWNER', '$OH1', true, 'Checked')" > /dev/null
OH2=$(reqp "$H" "+15125550952" extra); srv "select public.zella_number_order_decide('$OWNER', '$OH2', true, 'Checked')" > /dev/null
chk "both purchases are claimed within the plan (1 active + 2 = 3 of 3)" \
  "$(srv "select public.zella_number_order_claim('$OWNER', '$OH1') ->> 'status'")/$(srv "select public.zella_number_order_claim('$OWNER', '$OH2') ->> 'status'")" placing/placing
chk "a number assigned by hand while they are being bought: refused (1 + 2 being bought + 1 = 4 of 3)" "$(assign "$H" "+15125550953")" PHONE_NUMBER_LIMIT_REACHED
chk "a number assigned paused takes no slot, as before" "$(assign "$H" "+15125550954" paused)" ok
chk "switching that paused number on: refused too" "$(q "update public.business_phone_numbers set status = 'active' where e164 = '+15125550954'" | sed -n 's/^ERROR:  //p' | head -1)" PHONE_NUMBER_LIMIT_REACHED
q "update public.number_orders set status = 'needs_check' where id = '$OH2'" > /dev/null
chk "one needing a check still holds its slot" "$(assign "$H" "+15125550953")" PHONE_NUMBER_LIMIT_REACHED
chk "a bought number itself is made active within its slot (its own purchase isn't counted twice)" "$(assign "$H" "+15125550951")" ok
q "update public.number_orders set status = 'completed' where id = '$OH2'" > /dev/null
chk "one bought but not in Zella Voice yet still holds its slot" "$(assign "$H" "+15125550953")" PHONE_NUMBER_LIMIT_REACHED
q "update public.number_orders set status = 'failed' where id = '$OH2'" > /dev/null
chk "once that purchase failed, the slot is free again: the hand assignment goes through (3 of 3)" "$(assign "$H" "+15125550953")" ok
chk "and the plan still holds: a fourth is refused" "$(assign "$H" "+15125550955")" PHONE_NUMBER_LIMIT_REACHED

# ---- who may call what
chk "an admin without businesses.view can't read one business's orders" "$(srv "select public.zella_number_orders_list('$SUPPORT', 50, '$A')")" "NOT_ALLOWED"
chk "nor all of them" "$(srv "select public.zella_number_orders_list('$SUPPORT', 50)")" "NOT_ALLOWED"
for role in authenticated anon; do
  for call in "zella_number_orders_list('$OWNER', 50, '$A')" "zella_number_order_request('$OPS', 'purchase', '+15125550699', '$A', null, 'x y z', gen_random_uuid())" "zella_number_order_fits('$A', null)"; do
    v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.$call" 2>&1 | tail -1)
    [[ "$v" == *"permission denied"* ]] && ok "$role can't call ${call%%(*}" || bad "$role ${call%%(*}: $v"
  done
done
chk "grants: the list and the request only for the server, the check for nobody, the location order as before" \
  "$(q "select string_agg(coalesce(proacl::text, 'default'), ' ' order by proname) from pg_proc where proname in ('zella_number_orders_list', 'zella_number_order_request', 'zella_number_order_fits', 'zella_location_number_order') and pronamespace = 'public'::regnamespace")" \
  "{postgres=X/postgres,authenticated=X/postgres} {postgres=X/postgres} {postgres=X/postgres,service_role=X/postgres} {postgres=X/postgres,service_role=X/postgres}"

if [ -n "${NOW:-}" ]; then :   # the rollback needs the state before the file
elif [ "$applied" = 1 ]; then
  # ---- the rollback refuses what it can't do exactly
  pre=$(defs)
  out=$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)
  case "$out" in *ISOLATION_REQUIRED*) ok "the rollback refuses repeatable read";; *) bad "the rollback refuses repeatable read (got: ${out:0:160})";; esac
  chk "nothing undone at repeatable read" "$(defs)" "$pre"
  for sig in "zella_number_orders_list(uuid,integer,uuid)" "zella_number_order_claim(uuid,uuid)"; do
    saved=$(mktemp)
    "${P[@]}" -d "$DB" -c "select pg_get_functiondef('public.$sig'::regprocedure)" > "$saved"
    q "drop function public.$sig" > /dev/null
    out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
    case "$out" in *ROLLBACK_DRIFT*) ok "the rollback stops on ${sig%%(*} dropped since";; *) bad "the rollback stops on ${sig%%(*} dropped since (got: ${out:0:160})";; esac
    "${P[@]}" -d "$DB" -f "$saved" > /dev/null 2>&1; rm -f "$saved"
    q "revoke all on function public.$sig from public, anon, authenticated; grant execute on function public.$sig to service_role" > /dev/null
  done
  chk "the old list and request are not recreated" "$(q "select to_regprocedure('public.zella_number_orders_list(uuid,integer)') is null and to_regprocedure('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)') is null")" t
  chk "the test put the functions back" "$(defs)" "$pre"
  saved=$(mktemp); "${P[@]}" -d "$DB" -c "select pg_get_functiondef('public.zella_number_order_decide(uuid,uuid,boolean,text)'::regprocedure)" > "$saved"
  q "create or replace function public.zella_number_order_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
  out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
  case "$out" in *ROLLBACK_DRIFT*) ok "the rollback stops on a function changed since";; *) bad "the rollback stops on a function changed since (got: ${out:0:160})";; esac
  "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && bad "the file applies over a changed function" || ok "the file refuses a function changed since (VERSION_MISMATCH)"
  "${P[@]}" -d "$DB" -f "$saved" > /dev/null 2>&1; rm -f "$saved"
  chk "the test put it back again" "$(defs)" "$pre"
  # CodeAnt on #832: the trigger replaced, switched off or dropped since: refused, nothing undone
  TRG="create or replace trigger zella_number_orders_reserved before insert or update of status, business_id on public.business_phone_numbers for each row execute function public.zella_number_orders_reserved_trg()"
  for change in "create or replace trigger zella_number_orders_reserved before insert or update of status, business_id on public.business_phone_numbers for each row when (new.status = 'active') execute function public.zella_number_orders_reserved_trg()" \
                "alter table public.business_phone_numbers disable trigger zella_number_orders_reserved" \
                "drop trigger zella_number_orders_reserved on public.business_phone_numbers"; do
    q "$change" > /dev/null; changed=$(defs)
    out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
    case "$out" in *ROLLBACK_DRIFT*) ok "the rollback stops on the trigger changed since (${change%% zella*})";; *) bad "the rollback stops on the trigger changed since (${change%% zella*}) (got: ${out:0:160})";; esac
    chk "nothing undone (${change%% zella*})" "$(defs)" "$changed"
    q "$TRG; alter table public.business_phone_numbers enable trigger zella_number_orders_reserved" > /dev/null
  done
  chk "the test put the trigger back" "$(defs)" "$pre"

  # ---- rollback
  out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back" || bad "rollback: $(echo "$out" | grep -m1 ERROR)"
  out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back again" || bad "second rollback: $(echo "$out" | grep -m1 ERROR)"
  chk "after the rollback every definition, grant, the column and the constraint are exactly as before" "$(defs)" "$base"
  chk "after the rollback the archive is empty for this file" "$(q "select count(*) from public.zella_function_archive where migration = 'zella_number_orders_per_business'")" 0
  chk "after the rollback every order row is kept" "$(q "select count(*) >= $rows_before from public.number_orders")" t
  chk "after the rollback the old callers work: a second main purchase is accepted again" "$([[ "$(req "$A" "+15125550412")" =~ ^[0-9a-f-]{36}$ ]] && echo yes)" yes
  out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "applies again after the rollback" || bad "reapply: $(echo "$out" | grep -m1 ERROR)"
else
  bad "the rollback checks (the file didn't apply)"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
