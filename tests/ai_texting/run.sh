#!/usr/bin/env bash
# sql/zella_ai_texting.sql: two way AI texting, the server rules (architecture §14.3). On an ISOLATED copy of production
# plus the pending files before it (tests/lib/build_live.sh, tests/lib/pending_until.sh); never production (QA-1). No
# provider is called and nothing is texted: the switches are turned on only inside this throwaway database.
#   tests/ai_texting/run.sh            apply, every rule, cross business and wrong role, run again, exact rollback
#   BEFORE=1 tests/ai_texting/run.sh   the checks without the file (every one must fail)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTEST_DB:-zt_ai_texting}
. "$REPO/tests/lib/own_state.sh" zella_ai_texting   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\|WARNING\| *\^\)' | grep -v '^$' | tail -1; }
# as <user> <sql>: signed in as that user (two step sign in done), role authenticated, rolled back afterwards
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
set local role authenticated; $2; rollback;" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\|ROLLBACK\|SET\|BEGIN\)' | grep -v '^$' | tail -1; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local name=$1 want=$2 got=$3; [ "$got" = "$want" ] && ok "$name" || bad "$name: wanted '$want', got '$got'"; }
F="$REPO/sql/zella_ai_texting.sql"; RB="$REPO/sql/rollback/zella_ai_texting_rollback.sql"
SNAP() { "${P[@]}" -f "$REPO/tests/release_rehearsal/schema.sql" | md5sum | cut -c1-32; }

OWN=a7000000-0000-0000-0000-000000000001; RO=a7000000-0000-0000-0000-000000000002
AO=a7000000-0000-0000-0000-000000000003; AS=a7000000-0000-0000-0000-000000000004; BO=a7000000-0000-0000-0000-000000000005
A=b7000000-0000-0000-0000-00000000000a; B=b7000000-0000-0000-0000-00000000000b; C=b7000000-0000-0000-0000-00000000000c
D=b7000000-0000-0000-0000-00000000000d; E=b7000000-0000-0000-0000-00000000000e; R=b7000000-0000-0000-0000-00000000000f
N=b7000000-0000-0000-0000-000000000010
IND=c7000000-0000-0000-0000-000000000001; IREG=c7000000-0000-0000-0000-000000000002
REQ=d7000000-0000-0000-0000-000000000001
CV=$(q "select version from public.pricing_catalog_versions where is_current")

# fixtures: the price list's ai_texting rows (as the owner's v12 carries them, D-313) are written into the current
# version of this throwaway copy; the frozen-version trigger is bypassed for this fixture only
"${P[@]}" -c "set session_replication_role = replica;
   insert into public.pricing_addons (catalog_version, addon_code, kind, name, sort_order, price_cents, currency, billing)
   values ('$CV', 'ai_texting', 'service', 'Two way AI texting', 999, 1900, 'USD', 'monthly') on conflict do nothing;
   insert into public.pricing_addon_plans (catalog_version, addon_code, plan_code, availability, price_cents, max_quantity) values
     ('$CV', 'ai_texting', 'plan_core', 'price', 1900, 1), ('$CV', 'ai_texting', 'plan_nova', 'price', 1900, 1),
     ('$CV', 'ai_texting', 'plan_apex', 'included', null, null), ('$CV', 'ai_texting', 'plan_custom', 'contract', null, null) on conflict do nothing" > /dev/null
"${P[@]}" -c "insert into auth.users (id, email, invited_at) values ('$OWN', 'owner@zella.test', now()), ('$RO', 'readonly@zella.test', now()),
     ('$AO', 'owner@a.test', now()), ('$AS', 'staff@a.test', now()), ('$BO', 'owner@b.test', now());
   insert into public.platform_admins (user_id, role, is_active) values ('$OWN', 'zella_owner', true), ('$RO', 'read_only_admin', true);
   insert into public.platform_role_permissions (role, permission) values ('read_only_admin', 'businesses.view') on conflict do nothing;
   insert into public.industries (id, name, slug, is_active, regulated, launch_state) values ('$IND', 'Test Salons', 'zt-salons', true, false, 'launched'), ('$IREG', 'Test Dental', 'zt-dental', true, true, 'launched');
   insert into public.businesses (id, name, timezone, industry_id, onboarding_status) values
     ('$A', 'A Test Salon', 'America/New_York', '$IND', 'active'), ('$B', 'B Test Plumbing', 'America/New_York', '$IND', 'active'),
     ('$C', 'C Test Spa', 'America/New_York', '$IND', 'active'), ('$D', 'D Test Custom', 'America/New_York', '$IND', 'active'),
     ('$E', 'E Test Custom', 'America/New_York', '$IND', 'active'), ('$R', 'R Test Dental', 'America/New_York', '$IREG', 'active'),
     ('$N', 'N Test New', 'America/New_York', '$IND', 'started');
   insert into public.profiles (id) values ('$AO'), ('$AS'), ('$BO') on conflict do nothing;
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$AO', 'owner', 'active'), ('$A', '$AS', 'staff', 'active'), ('$B', '$BO', 'owner', 'active');
   insert into public.custom_plan_requests (id, business_id, plan_values, idempotency_key, values_hash, request_hash, requested_by, status)
     values ('$REQ', '$E', '{\"tier\": \"custom\", \"ai_texting\": true}', 'zt-req-e', 'h', 'h', '$OWN', 'approved')" > /dev/null || { echo "setup failed"; exit 1; }
plan() { q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
   values ('$1', coalesce((select max(version) from public.business_plans where business_id = '$1'), 0) + 1, '$2', 'monthly', 0, 0, 0, 0, 1, 1, 1, '{en}', '$3', 'h', '$CV') returning ai_texting" | head -1; }
cust() { q "insert into public.customers (business_id, first_name, phone) values ('$1', 'Casey', '$2') returning id" | head -1; }

checks() {
  # --- who may have it -------------------------------------------------------------------------------------------
  plan $A apex zt-plan-a >/dev/null; plan $B core zt-plan-b >/dev/null; plan $C nova zt-plan-c >/dev/null; plan $D custom zt-plan-d >/dev/null; plan $R apex zt-plan-r >/dev/null
  t "a Custom plan made from an approved request takes its ai_texting choice" t "$(plan $E custom "custom:$REQ")"
  t "a Core plan row never carries ai_texting" f "$(q "select ai_texting from public.business_plans where business_id = '$B'")"
  q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$C', '$CV', 'ai_texting', 1, 'chosen')" > /dev/null
  L() { q "select public.zella_setup_load_ai_texting('$OWN', '$1') ->> '$2'"; }
  t "Apex: included" included "$(L $A offer)"
  t "Core without the add-on: add-on offered" addon "$(L $B offer)"
  t "Core: the add-on price comes from the price list" 1900 "$(L $B addonPriceMinor)"
  t "Nova with the add-on chosen: add-on, active" "addon true" "$(L $C offer) $(L $C addonActive)"
  t "Custom without it in its plan" custom_not_included "$(L $D offer)"
  t "Custom with it in its plan" included "$(L $E offer)"
  t "no plan yet: not offered" not_offered "$(L $N offer)"
  t "the platform switch reads off" false "$(L $A platformLive)"
  t "the evaluation refuses ai_texting on Core" t "$(q "select (public.zella_plan_evaluate_internal('{\"tier\": \"core\", \"billing_interval\": \"monthly\", \"ai_texting\": true}') -> 'errors') ? 'ai_texting'")"
  t "the evaluation keeps a Custom plan's choice" true "$(q "select public.zella_plan_evaluate_internal('{\"tier\": \"custom\", \"billing_interval\": \"monthly\", \"ai_texting\": true}') #>> '{values,ai_texting}'")"
  # --- the setup save ---------------------------------------------------------------------------------------------
  S() { q "select public.zella_setup_save_ai_texting('${3:-$OWN}', '$1', '$2'::jsonb, '{}'::jsonb) ->> 'enabled'"; }
  # CodeAnt on #846: never switched on while Zella Voice texting isn't live (the switch is off here)
  t "texting not live: Apex can't switch it on" TEXTING_NOT_LIVE "$(S $A '{"enabled": true, "bookingsByText": true}')"
  t "texting not live: off can be saved" false "$(S $A '{"enabled": false, "bookingsByText": true}')"
  q "update public.platform_settings set value = 'true'::jsonb where key = 'ai_texting_live'" > /dev/null
  t "Core without the add-on can't turn it on" PLAN_NOT_INCLUDED "$(S $B '{"enabled": true, "bookingsByText": true}')"
  t "Custom without it can't turn it on" PLAN_NOT_INCLUDED "$(S $D '{"enabled": true, "bookingsByText": true}')"
  t "a regulated industry can't turn it on" REGULATED_STAFF_ONLY "$(S $R '{"enabled": true, "bookingsByText": true}')"
  t "off can always be saved" false "$(S $B '{"enabled": false, "bookingsByText": false}')"
  t "Nova with the add-on turns it on" true "$(S $C '{"enabled": true, "bookingsByText": true}')"
  t "Custom with it turns it on" true "$(S $E '{"enabled": true, "bookingsByText": true}')"
  t "Apex turns it on" true "$(S $A '{"enabled": true, "bookingsByText": true}')"
  q "update public.platform_settings set value = 'false'::jsonb where key = 'ai_texting_live'" > /dev/null
  t "texting switched off again: a setting already on can be saved on" true "$(S $A '{"enabled": true, "bookingsByText": true}')"
  # the switch stays off from here, as the checks below expect
  for bad_in in '{"enabled": true}' '{"enabled": "yes", "bookingsByText": true}' '{"enabled": true, "bookingsByText": true, "maxRepliesPerHour": 3}' \
                '{"enabled": true, "bookingsByText": true, "businessId": "x"}' '[]'; do
    t "refused input $bad_in" INVALID_INPUT "$(S $A "$bad_in")"
  done
  t "an unknown business" NOT_FOUND "$(S b7000000-0000-0000-0000-0000000000ff '{"enabled": false, "bookingsByText": true}')"
  t "an admin without businesses.manage" NOT_ALLOWED "$(S $A '{"enabled": false, "bookingsByText": true}' $RO)"
  t "the load needs the same admin" NOT_ALLOWED "$(q "select public.zella_setup_load_ai_texting('$RO', '$A')")"
  t "each change is audited with before and after (off saved, then on; the same save again isn't a change)" "2 true" "$(q "select count(*) || ' ' || coalesce(max(new_data ->> 'bookingsByText'), '') from public.audit_logs where business_id = '$A' and action = 'ai_texting.settings_updated'")"
  # --- who can call and read what (TEN-7, SEC-7) ---------------------------------------------------------------------
  t "a signed in user can't run the setup save" permission \
    "$(as $AO "select public.zella_setup_save_ai_texting('$AO', '$A', '{}'::jsonb, '{}'::jsonb)")"
  t "a signed in user can't claim work" permission "$(as $AO "select public.zella_ai_text_claim(5)")"
  t "the business's owner reads its settings" 1 "$(as $AO "select count(*) from public.business_ai_texting")"
  t "another business's owner reads none of them" 0 "$(as $BO "select count(*) from public.business_ai_texting where business_id = '$A'")"
  t "staff don't read the settings" 0 "$(as $AS "select count(*) from public.business_ai_texting")"
  t "a signed in user can't write the settings" permission \
    "$(as $AO "update public.business_ai_texting set bookings_by_text = false")"
  # --- an inbound text becomes one work item ------------------------------------------------------------------------
  CA=$(cust $A +15555550120); CB=$(cust $B +15555550121); CC=$(cust $C +15555550122); CR=$(cust $R +15555550123)
  IN() { q "select public.zella_handle_inbound_sms_keyword('$1', '$2', '$3') ->> 'action'" >/dev/null; }
  ITEMS() { q "select count(*) from public.ai_text_replies where business_id = '$1'"; }
  IN $A +15555550120 "Hi, can I come in on Tuesday?"
  t "a text to a business with it on makes one work item" 1 "$(ITEMS $A)"
  t "it is threaded into a text conversation the AI owns" "sms true 1" "$(q "select c.channel || ' ' || c.ai_handled || ' ' || (select count(*) from public.conversation_messages m where m.conversation_id = c.id and m.sender_type = 'customer') from public.conversations c where c.business_id = '$A'")"
  t "the inbound text is linked to the conversation" 1 "$(q "select count(*) from public.sms_messages s join public.ai_text_replies r on r.inbound_sms_id = s.id and s.conversation_id = r.conversation_id where s.business_id = '$A'")"
  IN $B +15555550121 "Is the shop open Sunday?"
  t "a business with it off: no work item" 0 "$(ITEMS $B)"
  IN $C +15555550122 "STOP"
  t "STOP never reaches the AI" 0 "$(ITEMS $C)"
  t "STOP still opts out at once" f "$(q "select public.zella_can_contact('$C', '$CC', 'sms', 'transactional')")"
  IN $C +15555550122 "HELP"; t "HELP never reaches the AI" 0 "$(ITEMS $C)"
  # CodeAnt on #851 (zella_ai_texting.sql:503): YES from a number that opted out is its opt-in word, as the keyword handler
  # reads it (zella_handle_inbound_sms_keyword), so it stays on the compliance path; once opted in, "Yes" is a reply
  IN $C +15555550122 "YES"; t "YES from a number that opted out never reaches the AI" 0 "$(ITEMS $C)"
  t "YES still opts it back in" t "$(q "select public.zella_can_contact('$C', '$CC', 'sms', 'transactional')")"
  # while any of its consents still says opted out (STOP opts out of marketing too), the handler reads YES as opt-in again
  IN $C +15555550122 "Yes"; t "YES again while a consent still says opted out stays with the handler" 0 "$(ITEMS $C)"
  # a number that never opted out: "Yes" is an answer, and the AI gets it (then the item is taken away for the rest)
  IN $A +15555550120 "Yes"; t "Yes from a number that never opted out is a reply the AI answers" 2 "$(ITEMS $A)"
  q "delete from public.ai_text_replies r using public.sms_messages s where s.id = r.inbound_sms_id and r.business_id = '$A' and s.message_body = 'Yes'" > /dev/null
  t "a second item for the same inbound text is refused (one reply per text)" ai_text_replies_one_per_inbound \
    "$("${P[@]}" -c "insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id, customer_id) select business_id, conversation_id, inbound_sms_id, customer_id from public.ai_text_replies where business_id = '$A' limit 1" 2>&1 | grep -o 'ai_text_replies_one_per_inbound' | head -1)"
  SB=$(q "select id from public.sms_messages where business_id = '$B' and direction = 'inbound' limit 1")
  t "an item can't point at another business's conversation" ai_text_replies_conversation_same_biz \
    "$("${P[@]}" -c "insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id) select '$B', conversation_id, '$SB' from public.ai_text_replies where business_id = '$A' limit 1" 2>&1 | grep -o 'ai_text_replies_[a-z_]*same_biz' | head -1)"
  # --- the claim decides (switches, readiness, ownership) -------------------------------------------------------------
  CL() { q "select public.zella_ai_text_claim(10)" >/dev/null; }
  ST() { q "select status || ' ' || coalesce(reason, '') from public.ai_text_replies where business_id = '$1' order by created_at desc limit 1"; }
  CL; t "no own number yet: a dry run with the reason" "dry_run no_own_number" "$(ST $A)"
  q "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15555550101', 'active'), ('$E', '+15555550105', 'active');
     insert into public.texting_registrations (business_id, status, approved_at) values ('$A', 'approved', now()), ('$E', 'approved', now())" > /dev/null
  IN $A +15555550120 "Tuesday at 3 works?"; CL
  t "AI texting off: a dry run with the reason (nothing sent)" "dry_run ai_texting_off" "$(ST $A)"
  q "update public.platform_settings set value = 'true' where key = 'ai_texting_live'" > /dev/null
  IN $A +15555550120 "Or Wednesday?"; CL
  t "texting off: a dry run with the reason" "dry_run texting_off" "$(ST $A)"
  t "no text was queued while either switch was off" 0 "$(q "select count(*) from public.sms_messages where business_id = '$A' and direction = 'outbound'")"
  q "insert into public.platform_settings (key, value) values ('sms_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null
  IN $A +15555550120 "Wednesday at 10?"
  ENV=$(q "select public.zella_ai_text_claim(10)")
  I1=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'itemId'"); T1=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'claimToken'")
  t "both switches on and ready: claimed for the AI" "claimed " "$(ST $A)"
  # the lease covers one text's worst case: 60 s for the AI, 30 s for the tool, 60 s for the AI again (CodeAnt on #851)
  t "the claim lease is 4 minutes, longer than one text's 150 second worst case" "240" "$(q "select round(extract(epoch from claim_expires_at - claimed_at)) from public.ai_text_replies where id = '$I1'")"
  t "the envelope carries the text and the first name" "Wednesday at 10? Casey" "$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'inboundText'") $(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'customerFirstName'")"
  t "the envelope carries no phone number" f "$(q "select '$ENV' like '%5555550120%'")"
  # night texts (owner, 16 Dec 2026, D-314): the AI replies any time and is told whether the business is open
  t "the envelope says whether the business is open now" true "$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'businessOpen'")"
  # the same facts as the call: the business context (without its tool list) and the knowledge search for this text
  t "the envelope carries the call's facts for this business" "t t f" "$(q "select ((('$ENV'::jsonb -> 'items') -> 0) -> 'business') ? 'hours'") $(q "select ((('$ENV'::jsonb -> 'items') -> 0) -> 'knowledge') ? 'results'") $(q "select ((('$ENV'::jsonb -> 'items') -> 0) -> 'business') ? 'tools'")"
  # --- tools are bound to the claimed item ----------------------------------------------------------------------------
  t "a wrong claim token is refused" CLAIM_INVALID "$(q "select public.zella_ai_text_tool('$I1', gen_random_uuid(), 'booking', 'availability', '{}'::jsonb)")"
  t "an unknown tool is refused" BAD_TOOL "$(q "select public.zella_ai_text_tool('$I1', '$T1', 'transfer', 'call', '{}'::jsonb)")"
  q "update public.business_ai_texting set bookings_by_text = false where business_id = '$A'" > /dev/null
  t "bookings by text off: booking is refused and logged" "not_allowed 1" \
    "$(q "select public.zella_ai_text_tool('$I1', '$T1', 'booking', 'book', '{\"start\": \"2030-01-01T15:00:00Z\"}'::jsonb) ->> 'status'") $(q "select jsonb_array_length(tool_log) from public.ai_text_replies where id = '$I1'")"
  q "update public.business_ai_texting set bookings_by_text = true where business_id = '$A'" > /dev/null
  # --- one business's data never reaches another (owner, 16 Dec 2026) -------------------------------------------------
  # A's text (customer CA) is claimed. B's customer and another A customer each have an appointment. Whatever the AI
  # puts in its arguments (another appointment, another number, another business), the tool sees only CA's own.
  CA2=$(cust $A +15555550126)
  AP() { q "insert into public.appointments (business_id, customer_id, title, start_time, end_time, status) values ('$1', '$2', '$3', '2030-03-0$4 15:00Z', '2030-03-0$4 16:00Z', 'scheduled') returning id" | head -1; }
  APA=$(AP $A $CA "Own visit" 4); APA2=$(AP $A $CA2 "Other customer visit" 5); APB=$(AP $B $CB "Other business visit" 6)
  TOOL() { q "select public.zella_ai_text_tool('$I1', '$T1', 'manage_booking', '$1', '$2'::jsonb) ->> '${3:-status}'"; }
  # three wrong tries a day lock a number out (zella_caller_verification); cleared before each check so each runs alone
  RESET() { q "delete from public.ai_call_verification_failures where business_id = '$A'" > /dev/null; }
  CODE() { q "select code from public.appointment_confirmation_codes where appointment_id = '$1'"; }
  FIND() { q "select coalesce(jsonb_agg(a -> 'appointment_id'), '[]') from jsonb_array_elements(coalesce(public.zella_ai_text_tool('$I1', '$T1', 'manage_booking', 'find', '$1'::jsonb) -> 'appointments', '[]')) a" | tr -d ' '; }
  t "find with the name and date shows only this customer's own appointment" "[\"$APA\"]" "$(FIND '{"name": "Casey", "date": "2030-03-04"}')"
  t "find with another business and number in the arguments still shows only its own" "[\"$APA\"]" \
    "$(FIND "{\"name\": \"Casey\", \"date\": \"2030-03-04\", \"business_id\": \"$B\", \"caller_number\": \"+15555550121\", \"phone\": \"+15555550121\"}")"
  RESET; t "find can't reach another customer's appointment in the same business" "[]" "$(FIND '{"name": "Casey", "date": "2030-03-05"}')"
  RESET; t "find can't reach another business's appointment" "[]" "$(FIND '{"name": "Casey", "date": "2030-03-06"}')"
  RESET; t "cancelling with another business's confirmation code is refused" code_mismatch "$(TOOL cancel "{\"confirmation_code\": \"$(CODE $APB)\"}")"
  RESET; t "even with its id, its business and its customer's number in the arguments" code_mismatch \
    "$(TOOL cancel "{\"confirmation_code\": \"$(CODE $APB)\", \"appointment_id\": \"$APB\", \"business_id\": \"$B\", \"caller_number\": \"+15555550121\", \"phone\": \"+15555550121\"}")"
  RESET; t "an own code can't be pointed at another business's appointment" code_mismatch "$(TOOL cancel "{\"confirmation_code\": \"$(CODE $APA)\", \"appointment_id\": \"$APB\"}")"
  t "the other business's and other customer's appointments are unchanged" "scheduled 2030-03-06 scheduled 2030-03-05 scheduled" \
    "$(q "select (select status || ' ' || (start_time at time zone 'UTC')::date from public.appointments where id = '$APB') || ' ' || (select status || ' ' || (start_time at time zone 'UTC')::date from public.appointments where id = '$APA2') || ' ' || (select status from public.appointments where id = '$APA')")"
  t "nothing about the other business was written to this text's log" f "$(q "select tool_log::text like '%$APB%' or tool_log::text like '%$B%' from public.ai_text_replies where id = '$I1'")"
  t "the envelope holds none of the other business's facts" f "$(q "select '$ENV' like '%B Test Plumbing%' or '$ENV' like '%$B%' or '$ENV' like '%5555550121%'")"
  t "a reply that says a booking changed without the backend confirming is refused" BOOKING_NOT_CONFIRMED \
    "$(q "select public.zella_ai_text_report('$I1', '$T1', '{\"kind\": \"reply\", \"text\": \"You are booked.\", \"bookingChanged\": true}'::jsonb)")"
  t "a bad outcome is refused" INVALID_INPUT "$(q "select public.zella_ai_text_report('$I1', '$T1', '{\"kind\": \"reply\", \"text\": 7}'::jsonb)")"
  # CodeAnt on #851 (4993190663): an expired claim can't report, as it can't use a tool
  q "update public.ai_text_replies set claim_expires_at = now() - interval '1 second' where id = '$I1'" > /dev/null
  t "an expired claim can't report" CLAIM_INVALID "$(q "select public.zella_ai_text_report('$I1', '$T1', '{\"kind\": \"failed\"}'::jsonb)")"
  q "update public.ai_text_replies set claim_expires_at = now() + interval '4 minutes' where id = '$I1'" > /dev/null
  t "a reply is queued" queued "$(q "select public.zella_ai_text_report('$I1', '$T1', '{\"kind\": \"reply\", \"text\": \"Wednesday at 10 is open. Shall I book it?\"}'::jsonb) ->> 'result'")"
  t "exactly one text, queued, from the conversation, with the stop line" "1 queued true" \
    "$(q "select count(*) || ' ' || max(status) || ' ' || bool_and(message_body like '%STOP%') from public.sms_messages where business_id = '$A' and direction = 'outbound'")"
  t "the AI's message is in the conversation" 1 "$(q "select count(*) from public.conversation_messages where business_id = '$A' and sender_type = 'ai'")"
  t "the reply is metered once" 1 "$(q "select count(*) from public.usage_records where business_id = '$A' and usage_type = 'ai_text_reply'")"
  t "a second report with the same token is refused" CLAIM_INVALID "$(q "select public.zella_ai_text_report('$I1', '$T1', '{\"kind\": \"reply\", \"text\": \"Again\"}'::jsonb)")"
  # --- no hourly reply limit (owner, 20 Dec 2026, D-32): the business's texts are the only limit (the message gate) --
  IN $A +15555550120 "Yes please"
  ENV=$(q "select public.zella_ai_text_claim(10)")
  t "a second text in the same hour is answered too" "claimed " "$(ST $A)"
  I6=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'itemId'"); T6=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'claimToken'")
  t "the AI can still hand a conversation to the team" handed_over \
    "$(q "select public.zella_ai_text_report('$I6', '$T6', '{\"kind\": \"handover\", \"reason\": \"asked_for_person\"}'::jsonb) ->> 'result'")"
  t "the conversation is now the team's" f "$(q "select ai_handled from public.conversations where business_id = '$A'")"
  t "the team got a notification record" 1 "$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'ai_texting_handover'")"
  IN $A +15555550120 "Hello?"; CL
  t "the team owns it: the AI stays silent" "skipped team_owns_conversation" "$(ST $A)"
  t "several texts waiting in one conversation are each answered, never handed over for their number" "claimed:,claimed:" "$(q "begin;
     update public.conversations set ai_handled = true where business_id = '$A';
     select public.zella_handle_inbound_sms_keyword('$A', '+15555550120', 'First question?') is null;
     select public.zella_handle_inbound_sms_keyword('$A', '+15555550120', 'Second question?') is null;
     select public.zella_ai_text_claim(10) is null;
     select string_agg(status || ':' || coalesce(reason, ''), ',' order by status || ':' || coalesce(reason, '')) from (select r.status, r.reason from public.ai_text_replies r
       join public.sms_messages m on m.id = r.inbound_sms_id where r.business_id = '$A' and m.message_body like '% question?') x;
     rollback;" | tail -1)"
  # --- Custom business E: handover, takeover during work, failures --------------------------------------------------
  CE=$(cust $E +15555550125)
  IN $E +15555550125 "This is the third time, I am furious"
  ENV=$(q "select public.zella_ai_text_claim(10)"); I2=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'itemId'"); T2=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'claimToken'")
  t "another business's token can't report this item" CLAIM_INVALID "$(q "select public.zella_ai_text_report('$I2', '$T1', '{\"kind\": \"failed\"}'::jsonb)")"
  t "an upset customer is handed over" handed_over "$(q "select public.zella_ai_text_report('$I2', '$T2', '{\"kind\": \"handover\", \"reason\": \"angry\", \"note\": \"Third complaint about the same booking.\"}'::jsonb) ->> 'result'")"
  t "high priority, the team's, with the note" "high false Third complaint about the same booking." \
    "$(q "select c.priority || ' ' || c.ai_handled || ' ' || r.handover_note from public.conversations c join public.ai_text_replies r on r.conversation_id = c.id where r.id = '$I2'")"
  q "update public.conversations set ai_handled = true, handover_at = null where business_id = '$E'" > /dev/null   # handed back (zella_inbox_handover(.., true))
  IN $E +15555550125 "Sorry, can I move my visit?"
  ENV=$(q "select public.zella_ai_text_claim(10)"); I3=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'itemId'"); T3=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'claimToken'")
  q "update public.conversations set ai_handled = false, handover_at = now() where business_id = '$E'" > /dev/null   # a team member took over meanwhile
  t "a takeover during the work wins: nothing is texted" "skipped 0" \
    "$(q "select public.zella_ai_text_report('$I3', '$T3', '{\"kind\": \"reply\", \"text\": \"Sure.\"}'::jsonb) ->> 'result'") $(q "select count(*) from public.sms_messages where business_id = '$E' and direction = 'outbound'")"
  q "update public.conversations set ai_handled = true, handover_at = null where business_id = '$E'" > /dev/null
  IN $E +15555550125 "Are you there?"
  ENV=$(q "select public.zella_ai_text_claim(10)"); I4=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'itemId'"); T4=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'claimToken'")
  t "a failure is retried later" "retry pending" "$(q "select public.zella_ai_text_report('$I4', '$T4', '{\"kind\": \"failed\"}'::jsonb) ->> 'result'") $(q "select status from public.ai_text_replies where id = '$I4'")"
  q "update public.ai_text_replies set attempts = max_attempts, status = 'claimed', claim_token = gen_random_uuid(), claim_expires_at = now() - interval '1 second' where id = '$I4'" > /dev/null; CL
  t "a timed out claim with no tries left is a dead letter with an alert" "dead_letter 1" \
    "$(q "select status from public.ai_text_replies where id = '$I4'") $(q "select count(*) from public.platform_alerts where business_id = '$E' and kind = 'ai_text_dead_letter'")"
  # --- opt-out after the text arrived, a keyword rule, regulated, message only --------------------------------------
  IN $E +15555550125 "One more question"
  q "update public.customers set do_not_sms = true where id = '$CE'" > /dev/null; CL
  t "opted out before the claim: skipped" "skipped opted_out" "$(ST $E)"
  q "update public.customers set do_not_sms = false where id = '$CE'" > /dev/null
  IN $E +15555550125 "Thanks"
  # keyword replies (owner, 16 Dec 2026, D-314: "AI answers all"): the rule's own reply isn't sent, the AI answers and
  # is told what the rule did
  q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts) values ('$E', '$CE', 'reply_after_hours', 'sms', now(), 2)" > /dev/null
  t "a keyword rule's own reply is left to the AI" "skipped ai_answers" "$(q "select status || ' ' || coalesce(outcome, '') from public.followup_tasks where business_id = '$E' order by created_at desc limit 1")"
  ENV=$(q "select public.zella_ai_text_claim(10)"); I5=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'itemId'"); T5=$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'claimToken'")
  t "the AI answers it, told what the rule did" '["after_hours"]' "$(q "select (('$ENV'::jsonb -> 'items') -> 0) ->> 'keywordActions'")"
  t "the AI's reply is queued" queued "$(q "select public.zella_ai_text_report('$I5', '$T5', '{\"kind\": \"reply\", \"text\": \"We are closed now. Shall I book you for tomorrow?\"}'::jsonb) ->> 'result'")"
  q "insert into public.business_ai_texting (business_id, enabled) values ('$R', true)" > /dev/null
  IN $R +15555550123 "Can you tell me about my results?"; CL
  t "a regulated industry: always the team" "handed_over regulated_industry" "$(ST $R)"
  q "insert into public.business_message_only (business_id, reason, set_by) values ('$E', 'test', '$OWN') on conflict do nothing" > /dev/null 2>&1
  if [ "$(q "select public.zella_message_only('$E')")" = t ]; then
    IN $E +15555550125 "Last one"; CL; t "message only mode: skipped" "skipped message_only" "$(ST $E)"
  else bad "could not put E in message only mode for the check"; fi
  # a business stopped for a failed payment (zella_payment_stop_automations, applied 21 Dec 2026: zella_message_only also
  # answers true while the stop is enforced): the AI never replies, nothing is queued, and it is told why
  SUBS0=$(q "select count(*) from public.subscriptions where business_id = '$A'")
  OUT0=$(q "select count(*) from public.sms_messages where business_id = '$A' and direction = 'outbound'")
  # the AI owns the conversation again for this check, so only the payment stop can stop the reply
  OWNED0=$(q "select string_agg(id || ':' || coalesce(ai_handled::text, 'null'), ',') from public.conversations where business_id = '$A' and channel = 'sms'")
  q "update public.conversations set ai_handled = true where business_id = '$A' and channel = 'sms'" > /dev/null
  q "update public.subscriptions set status = 'past_due', past_due_since = now() - interval '1 hour' where business_id = '$A';
     insert into public.subscriptions (business_id, status, past_due_since) select '$A', 'past_due', now() - interval '1 hour'
      where not exists (select 1 from public.subscriptions where business_id = '$A');
     update public.platform_settings set value = 'true'::jsonb where key = 'payment_stop_live'" > /dev/null
  t "stopped for payment: the message only check says so" t "$(q "select public.zella_message_only('$A')")"
  t "stopped for payment: the AI doesn't answer the customer" f "$(q "select public.zella_ai_text_answers('$A', '$CA')")"
  IN $A +15555550120 "Are you open Saturday?"; CL
  t "stopped for payment: the text is skipped, never answered" "skipped message_only" "$(ST $A)"
  t "stopped for payment: no reply was queued" "$OUT0" "$(q "select count(*) from public.sms_messages where business_id = '$A' and direction = 'outbound'")"
  q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live';
     update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
  [ "$SUBS0" = 0 ] && q "delete from public.subscriptions where business_id = '$A'" > /dev/null
  for pair in ${OWNED0//,/ }; do q "update public.conversations set ai_handled = ${pair##*:} where id = '${pair%%:*}'" > /dev/null; done
  t "the payment stop lifted: the message only check is off again" f "$(q "select public.zella_message_only('$A')")"
  # --- a typed inbox reply still works as before (one text path) ------------------------------------------------------
  q "insert into public.business_members (business_id, user_id, role, status) values ('$E', '$AO', 'staff', 'active')" > /dev/null
  t "a typed inbox reply is queued through the same path" queued \
    "$(as $AO "select public.zella_inbox_reply((select id from public.conversations where business_id = '$E' limit 1), 'We will call you today.')")"
  # a number that isn't a customer yet (owner, 16 Dec 2026, D-314): saved as a new lead, and the AI replies normally
  IN $C +15555550198 "Hi, do you do color?"
  t "an unknown number is saved as a new lead" "1 text_message new" "$(q "select count(*) || ' ' || max(source) || ' ' || max(lead_stage) from public.customers where business_id = '$C' and phone = '+15555550198'")"
  t "its text becomes a work item for the AI" 1 "$(ITEMS $C)"
  t "the text is linked to the new lead" t "$(q "select customer_id is not null from public.sms_messages where business_id = '$C' and from_number = '+15555550198'")"
  IN $B +15555550197 "Hello?"
  t "with AI texting off, an unknown number is not saved" 0 "$(q "select count(*) from public.customers where business_id = '$B' and phone = '+15555550197'")"
  # while the AI can't really answer (its switch off), a keyword rule replies as before: nobody is left without one
  q "update public.platform_settings set value = 'false' where key = 'ai_texting_live'" > /dev/null
  q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts) values ('$A', '$CA', 'reply_confirmed', 'sms', now(), 2)" > /dev/null
  t "AI texting off: the keyword rule's own reply stays to be sent" pending "$(q "select status from public.followup_tasks where business_id = '$A' and kind = 'reply_confirmed' order by created_at desc limit 1")"
  q "update public.platform_settings set value = 'true' where key = 'ai_texting_live'" > /dev/null
  # the reply worker is woken by the text (the owner's rule: event based; a timer only as a safety net)
  t "the wake trigger exists, switched off" D "$(q "select tgenabled from pg_trigger where tgname = 'zella_kick_ai_text_replies'")"
  t "nothing is called without the n8n address" not_set_up "$(q "begin; delete from public.platform_settings where key = 'n8n_base_url'; select public.zella_dispatch_ai_text_replies(); rollback")"
  q "insert into public.platform_settings (key, value) values ('n8n_base_url', '\"https://n8n.example.test\"') on conflict (key) do update set value = excluded.value" > /dev/null
  t "nothing is called without the n8n secret (as every worker)" no_secret "$(q "select public.zella_dispatch_ai_text_replies()")"
  t "nothing is called while the n8n master switch is off" switched_off "$(q "begin; insert into public.platform_settings (key, value) values ('n8n_dispatch_enabled', 'false') on conflict (key) do update set value = excluded.value; select public.zella_dispatch_ai_text_replies(); rollback")"
  # one worker run per waiting text, at most 10 at once, since each run claims one text (CodeAnt on #851). Inside a
  # transaction that is rolled back: the test copy's net.http_post only records the request, nothing is sent.
  if [ "$(q "select to_regclass('net.http_requests') is not null and exists (select 1 from pg_proc where pronamespace = to_regnamespace('vault') and proname = 'create_secret')")" = t ]; then
    t "three texts due: three worker runs asked for" "called 3" "$(q "begin; select vault.create_secret('zt-secret', 'zella_n8n_secret');
      update public.ai_text_replies set status = 'done', claim_token = null, claim_expires_at = null where status in ('pending', 'claimed');
      update public.ai_text_replies set status = 'pending', due_at = now() - interval '1 minute' where id in (select id from public.ai_text_replies order by created_at limit 3);
      select public.zella_dispatch_ai_text_replies(); select 'called ' || count(*) from net.http_requests where url like '%/ai-text-replies'; rollback")"
  fi
  if [ "$(q "select to_regnamespace('cron') is not null")" = t ]; then
    t "the safety net job exists, switched off" f "$(q "select active from cron.job where jobname = 'zella_ai_text_replies'")"
  fi
  q "update public.ai_text_replies set status = 'pending', due_at = now() - interval '10 minutes' where business_id = '$C'" > /dev/null
  q "update public.platform_settings set value = 'false' where key = 'ai_texting_live'" > /dev/null
  t "texts waiting while AI texting is off: counted, no alert" "1 0" "$(q "select public.zella_ai_text_queue_check()") $(q "select count(*) from public.platform_alerts where kind = 'ai_text_queue_waiting'")"
  q "update public.platform_settings set value = 'true' where key = 'ai_texting_live'" > /dev/null
  t "texts waiting more than 5 minutes while it is on: one alert" "1 1" "$(q "select public.zella_ai_text_queue_check()") $(q "select count(*) from public.platform_alerts where kind = 'ai_text_queue_waiting'")"
}

# up to 8 pass without the file: checks that something did NOT happen (no text, no leak, appointments unchanged) are true when nothing runs
if [ "${BEFORE:-}" = 1 ]; then
  checks; echo "$passes passed, $fails failed (before the file: the checks must fail)"; [ $passes -le 8 ]; exit $?
fi
before=$(SNAP)
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
after=$(SNAP)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(SNAP)" = "$after" ] && ok "a second run changes nothing (DB-2)" || bad "second run"
fi
t "the switch exists, off, in the switch list" "false 1" "$(q "select value::text from public.platform_settings where key = 'ai_texting_live'") $(q "select count(*) from public.live_switch_catalog where key = 'ai_texting_live'")"
t "the API roles can't turn the switch on directly" SECOND_PERSON_REQUIRED "$(q "set role service_role; update public.platform_settings set value = 'true' where key = 'ai_texting_live'")"
t "row security is on for both tables, with the two step sign in policy" 4 \
  "$(q "select count(*) from pg_class c join pg_policy p on p.polrelid = c.oid where c.relname in ('business_ai_texting', 'ai_text_replies') and c.relrowsecurity and p.polname in ('zella_mfa_required', 'business_ai_texting_read', 'ai_text_replies_read')")"
checks
# the rollback (owner, 16 Dec 2026, D-314): AI replies off, the AI's parts removed, every text and conversation kept
KEPT() { q "select (select count(*) from public.sms_messages) || ' ' || (select count(*) from public.conversations) || ' ' || (select count(*) from public.conversation_messages) || ' ' || (select count(*) from public.customers) || ' ' || (select count(*) from public.followup_tasks)"; }
kept=$(KEPT)
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs while AI texting is on and work items exist" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
t "every text, conversation, message, lead and task is kept" "$kept" "$(KEPT)"
t "the AI's parts are gone: no claim, no switch, no keyword or wake trigger" "t 0 0" \
  "$(q "select to_regprocedure('public.zella_ai_text_claim(integer)') is null") $(q "select count(*) from public.platform_settings where key = 'ai_texting_live'") $(q "select count(*) from pg_trigger where tgname in ('zella_ai_text_keyword', 'zella_kick_ai_text_replies', 'zella_ai_text_enqueue')")"
t "the work items are kept as the record of what the AI did" t "$(q "select (select count(*) from public.ai_text_replies) > 0")"
t "a saved Custom plan keeps its choice" t "$(q "select bool_or(ai_texting) from public.business_plans")"
# otherwise exact: with the kept records cleared (test rows only), the schema is as before the file
"${P[@]}" -c "drop table public.ai_text_replies; alter table public.business_plans drop column ai_texting" > /dev/null 2>&1
[ "$(SNAP)" = "$before" ] && ok "otherwise the rollback puts every schema item back exactly" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(SNAP)" = "$before" ] && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(SNAP)" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
"${P[@]}" -c "create or replace function public.zella_ai_text_claim(p_limit integer default 10) returns jsonb language sql as 'select null::jsonb'" > /dev/null
drift=$(SNAP)
t "the rollback refuses a changed function, nothing changed" "ROLLBACK_DRIFT $drift" "$(q "$(cat "$RB")") $(SNAP)"
t "the file refuses a changed function, nothing changed" "VERSION_MISMATCH $drift" "$(q "$(cat "$F")") $(SNAP)"
fi
echo "$passes passed, $fails failed"; [ $fails = 0 ]
