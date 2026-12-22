#!/usr/bin/env bash
# Self sign-up redesign (D-340): the card hold, automatic approval and the hold timeout job (sql/zella_signup_hold.sql;
# ARCHITECTURE §10.21.15), on an ISOLATED copy of production's schema (tests/lib/build_live.sh plus every pending file
# before this one, in deploy order), never production (QA-1). Made up people, businesses and Stripe ids only (SEC-4);
# nothing reaches Stripe: each Stripe answer and event is written here, as the worker would hand it over.
# Checks: apply, apply again, the rollback exact (and twice), apply again; drift refused both ways; the session's body
# (payment mode, a manual capture, the card saved, cards only, one time lines equal to the quote, no receipt email, no
# subscription, no setup fee price); the hold recorded only from Stripe for our own PaymentIntent (amount, customer,
# checkout, requires_capture, manual), once, with its deadline (the earlier of 6 days and capture_before minus 12
# hours), the Radar risk and the card's country; no agreement or a second hold released at once; the quick Teach Ava
# step (1 to 3 questions with answers); the checklist needs the seven cards and a valid hold; Submit; every automatic
# approval rule refusing on its own (switch, matches, other roles, industry, ID, hold, fraud check, US card, first
# submission, default model), a free email domain not blocking it; automatic approval (the default model, no approver,
# the capture queued as step 1, J1, the audit row, the alert); the capture confirmed only by payment_intent.succeeded
# (payment, ledger, our invoice record and receipt, A1, the first period and its allowances, the subscription queued
# with its anchor one period later and no proration), once; the subscription linked; a person's approval and decline
# (the hold released, nothing refunded, Y4); Stripe's cancel (hold_released, Y3); the sweep's day 4, day 5 and deadline
# actions once each, even with two workers at once; an approved hold never released by the sweep; a lapsed hold after
# approval (Y5, pay again, captured at once); the gate after the hold; rollback refuses while in use.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zshold_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zshold_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
# every pending file before this one, as a deploy applies them
for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_signup_hold$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_signup_hold.sql"; RB="$REPO/sql/rollback/zella_signup_hold_rollback.sql"
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
claims() { case "$2" in
  fresh) echo "json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text" ;;
  *) echo "json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal1')::text" ;; esac; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "select set_config('request.jwt.claims', $(claims "$1" "${3:-plain}"), true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | pick; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')
 union all select 'c ' || table_name || '.' || column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '') from information_schema.columns where table_schema = 'public'
 union all select 'k ' || conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 'i ' || indexname || ' ' || indexdef from pg_indexes where schemaname = 'public'
 union all select 'cg ' || grantee || ' ' || table_name || '.' || column_name || ' ' || privilege_type from information_schema.column_privileges where table_schema = 'public'
 union all select 'r ' || grantee || ' ' || specific_name || ' ' || privilege_type from information_schema.routine_privileges where routine_schema = 'public'
 union all select 's ' || key || ' ' || value::text from public.platform_settings
 union all select 'j ' || jobname || ' ' || schedule from cron.job
 union all select 'a ' || migration || ' ' || signature from public.zella_function_archive) t"

# --- apply, again, rollback exact, twice, apply again
BEFORE_SNAP=$(q "$SNAP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "passed $passes, failed $fails"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_signup_hold'")" = "23" ] && ok "22 replaced functions and the cron job recorded" || bad "archive rows"
[ "$(q "select count(*) from cron.job where jobname = 'zella_signup_hold_sweep' and schedule = '*/15 * * * *'")" = "1" ] && ok "the sweep runs every 15 minutes" || bad "cron"
[ "$(q "select value from public.platform_settings where key = 'signup_auto_approve_live'")" = "false" ] && ok "automatic approval is off" || bad "switch"
r=$(q "select 'payment_intent.amount_capturable_updated' = any (public.zella_stripe_event_types()) and 'payment_intent.canceled' = any (public.zella_stripe_event_types())")
[ "$r" = "t" ] && ok "the two hold events are stored" || bad "event types"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (functions, columns, constraints, indexes, grants, settings, cron, archive)" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "re-apply"
# drift refused: an owned function changed since
q "create or replace function public.zella_signup_hold_deadline(p_held timestamptz, p_capture_before timestamptz) returns timestamptz language sql immutable set search_path = public as \$\$ select p_held \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "drift: apply refused" || bad "drift apply: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_DRIFT" ] && ok "drift: rollback refused" || bad "drift rollback: $r"
"${P[@]}" -f "$RB" > /dev/null 2>&1; q "drop function public.zella_signup_hold_deadline(timestamptz, timestamptz)" > /dev/null 2>&1
# (the drifted function is gone: the file applies again from the archive state)
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies after the drift is removed" || bad "apply after drift: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
r=$(q "select public.zella_signup_hold_deadline('2026-12-01 00:00+00', '2026-12-08 00:00+00') || '|' || public.zella_signup_hold_deadline('2026-12-01 00:00+00', '2026-12-05 00:00+00')")
[ "$r" = "2026-12-07 00:00:00+00|2026-12-04 12:00:00+00" ] && ok "deadline: 6 days, or capture_before minus 12 hours when earlier" || bad "deadline: $r"

# --- fixtures
U=5d000000-0000-0000-0000-0000000000; OWNER=${U}0a; A1=${U}a1; A2=${U}a2; A3=${U}a3; A4=${U}a4; A5=${U}a5; A6=${U}a6; A7=${U}a7
BB=5d000000-0000-0000-0000-0000000001; B1=${BB}b1; B2=${BB}b2; B3=${BB}b3; B4=${BB}b4; B5=${BB}b5; B6=${BB}b6; B7=${BB}b7
IND=$(q "select id from public.industries where slug = 'plumbing'")
q "update public.industries set is_active = true, launch_state = 'launched', regulated = false where id = '$IND'" > /dev/null
CAT=$(q "select version from public.pricing_catalog_versions where is_current")
ADDON=$(q "select ad.addon_code from public.pricing_addon_plans ap join public.pricing_addons ad using (catalog_version, addon_code)
            where ap.catalog_version = '$CAT' and ap.plan_code = 'plan_nova' and ap.availability = 'price' and ad.billing = 'monthly'
              and coalesce(ap.price_cents, ad.price_cents) > 0 order by 1 limit 1")
ADDON_PRICE=$(q "select coalesce(ap.price_cents, ad.price_cents) from public.pricing_addon_plans ap join public.pricing_addons ad using (catalog_version, addon_code)
            where ap.catalog_version = '$CAT' and ap.plan_code = 'plan_nova' and ad.addon_code = '$ADDON'")
NOVA=$(q "select monthly_price_cents from public.pricing_plans where catalog_version = '$CAT' and tier = 'nova'")
FEE=$(q "select setup_fee_cents from public.pricing_plans where catalog_version = '$CAT' and tier = 'nova'")
EXP=$((NOVA + FEE + ADDON_PRICE))
PLAN="jsonb_build_object('plan', jsonb_build_object('catalog_version', '$CAT', 'tier', 'nova', 'plan_code', 'plan_nova', 'interval', 'monthly', 'addons', jsonb_build_array('$ADDON')))"
q "insert into auth.users (id, email, invited_at) values ('$OWNER','owner@hold.test',now()), ('$A1','alex@examplepipe.test',now()), ('$A2','sam@otherpipe.test',now()),
     ('$A3','kim@thirdpipe.test',now()), ('$A4','lee@fourthpipe.test',now()), ('$A5','pat@fifthpipe.test',now()), ('$A6','jo@sixthpipe.test',now()), ('$A7','ru@seventhpipe.test',now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin)
     select b, n, '$IND', 'started', false, 'America/Chicago', 'self_signup' from (values ('$B1'::uuid, 'Example Pipe Pros'), ('$B2', 'Other Pipe Co'),
       ('$B3', 'Third Pipe Co'), ('$B4', 'Fourth Pipe Co'), ('$B5', 'Fifth Pipe Co'), ('$B6', 'Sixth Pipe Co'), ('$B7', 'Seventh Pipe Co')) v(b, n);
   insert into public.signup_applications (user_id, business_id, status, draft, review, risk_flags)
     values ('$A1', '$B1', 'reviewed', $PLAN, '{\"stale\": false}', '{\"free_email\": true}');
   insert into public.platform_settings (key, value) values ('app_base_url', '\"https://app.zellavoice.test\"'::jsonb) on conflict (key) do update set value = excluded.value;
   insert into public.platform_settings (key, value) values ('voice_llm_model', '\"model-default\"') on conflict (key) do update set value = excluded.value;
   update public.platform_settings set value = 'true'::jsonb where key in ('self_signup_live', 'payments_live');
   update public.platform_settings set value = 'false'::jsonb where key = 'email_live'" > /dev/null || { echo "FAIL fixtures"; exit 1; }
H=$(q "select encode(sha256(convert_to(public.zella_billing_autopay_consent_text(true), 'UTF8')), 'hex')")
APP() { q "select id from public.signup_applications where user_id = '$1'"; }
AP1=$(APP "$A1")

# --- the payment page: the session is a hold
r=$(as "$A1" "select public.zella_signup_checkout_preview() ->> 'refund_promise'")
[[ "$r" == "No free trial. We hold this amount on your card and charge it only when Zella Voice approves your business."* ]] && ok "the page's promise: a hold, charged only at approval" || bad "promise: $r"
r=$(as "$A1" "select public.zella_signup_checkout_start('hold-key-1234', $EXP) ->> 'status'"); [ "$r" = "preparing" ] && ok "payment starts" || bad "start: $r"
C=$(q "select checkout_id from public.signup_checkouts where application_id = '$AP1'")
send() {   # the next command marked sent with a made up Stripe id, then its after-hook, as the worker does
  local id kind; id=$(q "select public.zella_signup_checkout_continue('$C', false)"); [ -n "$id" ] || { echo "none"; return; }
  kind=$(q "select kind from public.billing_outbox where id = '$id'")
  q "update public.billing_outbox set status = 'sent', stripe_id = '$2', response = coalesce(body, '{}'::jsonb) || jsonb_build_object('id', '$2', 'livemode', false) || '$3'::jsonb where id = '$id'" > /dev/null
  q "select public.zella_stripe_after_$1(o) from public.billing_outbox o where id = '$id'" > /dev/null
  echo "$kind:$(q "select body ->> 'unit_amount' from public.billing_outbox where id = '$id'")"
}
r=$(send customer cus_hold1 '{}'); [ "${r%%:*}" = "customer" ] && ok "1: the customer" || bad "customer: $r"
r=$(send product prod_hold1 '{}'); [ "${r%%:*}" = "product" ] && ok "2: the product" || bad "product: $r"
r=$(send price price_plan1 '{}'); [ "$r" = "price:$NOVA" ] && ok "3: the recurring plan price (for the subscription at approval)" || bad "plan price: $r"
r=$(send price price_addon1 '{}'); [ "$r" = "price:$ADDON_PRICE" ] && ok "4: the add-on's recurring price, and no setup fee price" || bad "addon price: $r"
NX=$(q "select public.zella_signup_checkout_continue('$C', false)")
r=$(q "select body ->> 'mode', body #>> '{payment_intent_data,capture_method}', body #>> '{payment_intent_data,setup_future_usage}',
          body -> 'payment_method_types', body ->> 'ui_mode', body ? 'subscription_data', body ? 'receipt_email', body #> '{payment_intent_data}' ? 'receipt_email',
          body ? 'payment_method_collection', body #>> '{payment_intent_data,metadata,kind}',
          (select sum((x #>> '{price_data,unit_amount}')::bigint * (x ->> 'quantity')::int) from jsonb_array_elements(body -> 'line_items') x),
          (select bool_and(x #>> '{price_data,product}' = 'prod_hold1' and x ? 'price' = false) from jsonb_array_elements(body -> 'line_items') x)
        from public.billing_outbox where id = '$NX'" | tr '|' ' ')
[ "$r" = "payment manual off_session [\"card\"] custom f f f f signup_hold $EXP t" ] && ok "5: the session: payment mode, a manual capture, the card saved, cards only, one time lines equal to the quote on our product, no receipt email, no subscription" || bad "session body: $r"
r=$(send checkout_session cs_hold1 "{\"url\": null, \"amount_total\": $EXP, \"expires_at\": $(($(date +%s) + 3600))}"); [ "${r%%:*}" = "checkout_session" ] && ok "the session opens" || bad "session: $r"
r=$(as "$A1" "select public.zella_signup_checkout_agree('$H', $EXP) ->> 'status'"); [ "$r" = "agreed" ] && ok "the agreement at Authorize" || bad "agree: $r"

evt() { # event id, type, object json
  local oid otype id
  oid=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['id'])"); otype=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['object'])")
  q "select public.zella_stripe_event_store(jsonb_build_object('id', '$1', 'type', '$2', 'livemode', false, 'created', extract(epoch from now())::bigint, 'data', jsonb_build_object('object', jsonb_build_object('id', '$oid', 'object', '$otype'))), false)" > /dev/null
  id=$(q "select id from public.billing_events where external_event_id = '$1'")
  q "update public.billing_events set next_attempt_at = now() where id = '$id'" > /dev/null
  q "select public.zella_stripe_apply_event('$id', \$j\$$3\$j\$::jsonb, false)"
}
pi() { # id status amount [customer] [checkout] [risk] [country] [capture_before seconds from now] [charge expanded]
  python3 - "$@" <<'PY'
import json, sys, time
a = sys.argv[1:] + [""] * 9
pid, st, amt, cus, chk, risk, country, cap, expand = a[:9]
ch = {"id": "ch_" + pid[3:], "object": "charge", "outcome": {"risk_level": risk or "normal"},
      "payment_method_details": {"card": {"capture_before": int(time.time()) + int(cap or 7 * 86400), "country": country or "US", "last4": "4242", "brand": "visa"}}}
print(json.dumps({"id": pid, "object": "payment_intent", "status": st, "capture_method": "manual", "amount": int(amt), "amount_capturable": int(amt) if st == "requires_capture" else 0,
  "amount_received": int(amt) if st == "succeeded" else 0, "currency": "usd", "customer": cus or "cus_hold1", "payment_method": "pm_hold1", "livemode": False,
  "metadata": {"checkout_id": chk, "business_id": "", "kind": "signup_hold"}, "latest_charge": ch["id"] if expand == "no" else ch}))
PY
}
PI_OK=$(pi pi_hold1 requires_capture $EXP cus_hold1 "$C" | python3 -c "import json,sys; o=json.load(sys.stdin); o['metadata']['business_id']='$B1'; print(json.dumps(o))")
# the session completes first: it links the PaymentIntent; nothing is held or paid by it
SESS="{\"id\": \"cs_hold1\", \"object\": \"checkout.session\", \"status\": \"complete\", \"mode\": \"payment\", \"customer\": \"cus_hold1\", \"payment_intent\": \"pi_hold1\", \"amount_total\": $EXP, \"currency\": \"usd\", \"livemode\": false, \"metadata\": {}}"
r=$(evt evt_s1 checkout.session.completed "$SESS"); [ "$r" = "applied" ] && ok "session completed: applied" || bad "session completed: $r"
r=$(q "select local_kind || ':' || expected_amount_minor || ':' || (local_id = '$C') from public.billing_stripe_links where stripe_id = 'pi_hold1'")
[ "$r" = "signup_hold:$EXP:true" ] && ok "the session links its PaymentIntent to the checkout" || bad "link: $r"
[ "$(q "select status from public.signup_applications where id = '$AP1'")" = "reviewed" ] && ok "a completed session holds nothing by itself" || bad "status after session"
# binding refusals: amount, customer, another checkout, not expanded (tried again)
r=$(evt evt_b1 payment_intent.amount_capturable_updated "$(echo "$PI_OK" | python3 -c "import json,sys; o=json.load(sys.stdin); o['amount']=o['amount_capturable']=1000; print(json.dumps(o))")")
[ "$r" = "quarantined" ] && ok "a different amount: never held (quarantined)" || bad "amount: $r"
r=$(evt evt_b2 payment_intent.amount_capturable_updated "$(echo "$PI_OK" | python3 -c "import json,sys; o=json.load(sys.stdin); o['customer']='cus_other'; print(json.dumps(o))")")
[ "$r" = "quarantined" ] && ok "another customer: never held" || bad "customer: $r"
r=$(evt evt_b3 payment_intent.amount_capturable_updated "$(echo "$PI_OK" | python3 -c "import json,sys; o=json.load(sys.stdin); o['latest_charge']='ch_x'; print(json.dumps(o))")")
[ "$r" = "retry" ] && ok "the charge not fetched: tried again, nothing held" || bad "not expanded: $r"
r=$(evt evt_b4 payment_intent.amount_capturable_updated "$(echo "$PI_OK" | python3 -c "import json,sys; o=json.load(sys.stdin); o['status']='requires_payment_method'; print(json.dumps(o))")")
[ "$r" = "quarantined" ] && ok "not requires_capture: never held" || bad "status: $r"
[ "$(q "select status || ':' || coalesce(hold_payment_intent, 'none') from public.signup_applications where id = '$AP1'")" = "reviewed:none" ] && ok "nothing held after the refusals" || bad "held after refusals"
# the hold
r=$(evt evt_h1 payment_intent.amount_capturable_updated "$PI_OK"); [ "$r" = "applied" ] && ok "the hold: applied" || bad "hold: $r"
r=$(q "select status, hold_payment_intent, hold_amount_minor, hold_risk_level, hold_card_country, abs(extract(epoch from hold_deadline - (held_at + interval '6 days'))) < 5,
          (select status from public.billing_checkouts where id = '$C') from public.signup_applications where id = '$AP1'" | tr '|' ' ')
[ "$r" = "held pi_hold1 $EXP normal US t completed" ] && ok "held: the amount, the fraud check, the card's country, the deadline 6 days on" || bad "held: $r"
[ "$(q "select count(*) from public.platform_emails where code = 'Y1' and business_id = '$B1' and subject = 'Card held, nothing charged yet'")" = "1" ] && ok "Y1 card held (recorded)" || bad "Y1"
r=$(evt evt_h2 payment_intent.amount_capturable_updated "$PI_OK"); [ "$r" = "applied" ] && [ "$(q "select count(*) from public.platform_emails where code = 'Y1'")" = "1" ] \
  && ok "the same hold again: nothing new" || bad "hold repeat: $r"
r=$(as "$A1" "select public.zella_signup_checkout_status() ->> 'payment'"); [ "$r" = "held" ] && ok "the applicant sees held, not paid" || bad "status: $r"
[ "$(q "select count(*) from public.payments where business_id = '$B1'")" = "0" ] && ok "a hold is no payment" || bad "payment at hold"

# --- the gate and the checklist after the hold
r=$(as "$A1" "select public.zella_signup_plan_choose('core', 'monthly', '{}')"); [ "$r" = "STEP_CLOSED" ] && ok "the plan is closed after the hold" || bad "plan after hold: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('top_questions', '{\"items\": []}', true)"); [ "$r" = "TOP_QUESTIONS_REQUIRED" ] && ok "quick Teach Ava: at least one question" || bad "top q empty: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('top_questions', '{\"items\": [{\"question\": \"Do you fix water heaters?\", \"answer\": \"Yes\"}, {\"question\": \"q2?\", \"answer\": \"a\"}, {\"question\": \"q3?\", \"answer\": \"a\"}, {\"question\": \"q4?\", \"answer\": \"a\"}]}', true)")
[ "$r" = "TOP_QUESTIONS_REQUIRED" ] && ok "quick Teach Ava: at most three" || bad "top q four: $r"
r=$(as "$A1" "select public.zella_signup_teach_save('top_questions', '{\"items\": [{\"question\": \"Do you fix water heaters?\", \"answer\": \"Yes, same day.\"}]}', true) ->> 'quick_done'")
[ "$r" = "true" ] && ok "quick Teach Ava saved after the hold too" || bad "top q: $r"
q "update public.signup_applications set phone_choice = 'new', reserved_area_code = '512', draft = jsonb_set(draft, '{checklist}', '{\"notifications\": {\"email\": true}}') where id = '$AP1';
   insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, uploaded_by, status)
     values ('$B1', 'owner_identity', '$B1/owner_identity/11111111-1111-1111-1111-111111111111.jpg', 'id.jpg', 'image/jpeg', 1000, '$A1', 'pending_review')" > /dev/null
r=$(as "$A1" "select public.zella_signup_submit()"); [ "$r" = "CHECKLIST_INCOMPLETE" ] && ok "Submit needs the seven Teach Ava cards" || bad "submit no cards: $r"
r=$(as "$A1" "select (public.zella_signup_checklist_status() -> 'items' -> 'teach' ->> 'confirmed') || ':' || (public.zella_signup_checklist_status() -> 'items' -> 'hold' ->> 'state')")
[ "$r" = "0:held" ] && ok "the checklist shows the cards and the hold" || bad "items: $r"
for s in services hours service_area questions emergencies transfers never_say; do
  as "$A1" "select public.zella_signup_teach_save('$s', '{\"items\": [\"x\"]}', true)" > /dev/null
done
r=$(q "select status from public.signup_applications where id = '$AP1'"); [ "$r" = "checklist_done" ] && ok "the seven cards finish the checklist" || bad "after cards: $r"

# --- automatic approval: each rule on its own (each tried in a transaction that is rolled back)
q "update public.signup_applications set status = 'submitted', submitted_at = now(), submit_count = 1 where id = '$AP1'" > /dev/null
try() { "${P[@]}" -c "set client_min_messages = warning" -c "begin; update public.platform_settings set value = 'true'::jsonb where key = 'signup_auto_approve_live'; $1; select (x ->> 'approved') || ':' || coalesce(x -> 'reasons' ->> 0, '') from (select public.zella_signup_auto_decide('$AP1') x) s; rollback;" 2>&1 | grep -v '^$' | tail -1; }
r=$(try "select 1"); [ "$r" = "true:" ] && ok "a clean sign-up passes every rule (a free email address does not block it)" || bad "clean: $r"
r=$("${P[@]}" -c "begin; select (public.zella_signup_auto_decide('$AP1') ->> 'approved'); rollback;" | grep -v '^$' | tail -1); [ "$r" = "false" ] && ok "switch off: never automatic" || bad "switch: $r"
r=$(try "update public.signup_applications set risk_flags = '{\"matches\": [{\"kind\": \"business\", \"level\": \"low\", \"matched\": [\"name\"]}], \"strong\": false}' where id = '$AP1'"); [[ "$r" == false:It\ looks\ like\ another\ business* ]] && ok "rule: a match of any level waits" || bad "match: $r"
r=$(try "update public.signup_applications set risk_flags = '{\"existing_owner_of\": [\"x\"]}' where id = '$AP1'"); [ "$r" = "false:This person already owns or works at another business" ] && ok "rule: an owner elsewhere waits" || bad "owner: $r"
r=$(try "update public.signup_applications set risk_flags = '{\"staff_at\": [\"x\"]}' where id = '$AP1'"); [ "$r" = "false:This person already owns or works at another business" ] && ok "rule: staff elsewhere waits" || bad "staff: $r"
r=$(try "update public.industries set regulated = true where id = '$IND'"); [ "$r" = "false:The industry needs our team" ] && ok "rule: a regulated industry waits" || bad "industry: $r"
r=$(try "update public.industries set launch_state = 'pilot' where id = '$IND'"); [ "$r" = "false:The industry needs our team" ] && ok "rule: an industry not launched waits" || bad "industry launch: $r"
r=$(try "delete from public.business_verification_documents where business_id = '$B1'"); [ "$r" = "false:No ID photo yet" ] && ok "rule: no ID waits" || bad "id: $r"
r=$(try "update public.signup_applications set hold_deadline = now() + interval '20 hours' where id = '$AP1'"); [ "$r" = "false:The card hold isn't valid for at least another day" ] && ok "rule: a hold ending within 24 hours waits" || bad "hold time: $r"
r=$(try "update public.signup_checkouts set consent_sha256 = repeat('0', 64) where checkout_id = '$C'"); [ "$r" = "false:The card hold isn't valid for at least another day" ] && ok "rule: no agreement recorded waits" || bad "agreement: $r"
r=$(try "update public.signup_applications set hold_risk_level = 'elevated' where id = '$AP1'"); [ "$r" = "false:The payment service's fraud check wasn't normal" ] && ok "rule: the fraud check elevated waits" || bad "radar: $r"
r=$(try "update public.signup_applications set hold_card_country = 'CA' where id = '$AP1'"); [ "$r" = "false:The card isn't from the United States" ] && ok "rule: a card from outside the US waits" || bad "country: $r"
r=$(try "update public.signup_applications set submit_count = 2 where id = '$AP1'"); [ "$r" = "false:Sent back after changes" ] && ok "rule: a resubmission waits" || bad "resubmit: $r"
r=$(try "update public.platform_settings set value = 'null'::jsonb where key = 'voice_llm_model'"); [ "$r" = "false:No default AI model is set" ] && ok "rule: no default AI model waits" || bad "model: $r"
q "update public.signup_applications set status = 'checklist_done', submitted_at = null, submit_count = 0 where id = '$AP1'" > /dev/null

# --- Submit with the switch on: approved automatically, the capture is step 1
q "update public.platform_settings set value = 'true'::jsonb where key = 'signup_auto_approve_live';
   insert into public.platform_alerts (kind, title, detail, severity, business_id, dedupe_key) values ('signup_submitted', 'x', 'x', 'warning', '$B1', '$AP1')
   on conflict do nothing" > /dev/null
r=$(as "$A1" "select public.zella_signup_submit() ->> 'status'"); [ "$r" = "approved" ] && ok "Submit: approved automatically" || bad "auto submit: $r"
r=$(q "select a.status, a.decision_source, coalesce(a.decided_by::text, 'none'), coalesce(j.ai_model, 'default'), coalesce(j.approved_by::text, 'none'), j.steps -> 0 ->> 'key', j.steps -> 0 ->> 'state'
        from public.signup_applications a join public.signup_provision_jobs j on j.application_id = a.id where a.id = '$AP1'" | tr '|' ' ')
[ "$r" = "approved auto none default none payment running" ] && ok "the default model, no approver, step 1 the capture" || bad "auto approve: $r"
r=$(q "select count(*) || ':' || min(path) || ':' || min(idempotency_key) from public.billing_outbox where kind = 'signup_capture' and local_id = '$AP1'")
[ "$r" = "1:/v1/payment_intents/pi_hold1/capture:signup-capture:pi_hold1" ] && ok "the capture is queued once, with its own key" || bad "capture queued: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'signup.auto_approved' and entity_id = '$AP1'")" = "1" ] && ok "the audit records the automatic decision" || bad "audit"
[ "$(q "select count(*) from public.platform_emails where code = 'J1' and business_id = '$B1'")" = "1" ] && ok "J1 approved (recorded)" || bad "J1"
[ "$(q "select count(*) from public.platform_alerts where kind = 'signup_auto_approved' and business_id = '$B1'")" = "1" ] && ok "the owners are told to check the ID" || bad "auto alert"
r=$(q "select (public.zella_admin_signup_row(a) ->> 'automatic') || ':' || (public.zella_admin_signup_row(a) ->> 'id_to_check') from public.signup_applications a where id = '$AP1'")
[ "$r" = "true:true" ] && ok "the queue shows Approved automatically and ID to check" || bad "row: $r"
r=$(evt evt_s2 payment_intent.amount_capturable_updated "$(echo "$PI_OK" | sed 's/pi_hold1/pi_hold9/')")
[ "$r" = "applied" ] && [ "$(q "select count(*) from public.billing_outbox where kind = 'signup_release' and idempotency_key = 'signup-release:pi_hold9'")" = "1" ] \
  && [ "$(q "select hold_payment_intent from public.signup_applications where id = '$AP1'")" = "pi_hold1" ] && ok "a second hold on the same checkout: released at once, never the application's" || bad "second hold: $r"

# --- the capture, confirmed only by Stripe
PI_PAID=$(echo "$PI_OK" | python3 -c "import json,sys; o=json.load(sys.stdin); o['status']='succeeded'; o['amount_received']=o['amount']; o['amount_capturable']=0; print(json.dumps(o))")
r=$(evt evt_c1 payment_intent.succeeded "$(echo "$PI_PAID" | python3 -c "import json,sys; o=json.load(sys.stdin); o['amount_received']=100; print(json.dumps(o))")")
[ "$r" = "quarantined" ] && ok "a capture of another amount: never granted" || bad "capture amount: $r"
r=$(evt evt_c2 payment_intent.succeeded "$PI_PAID"); [ "$r" = "applied" ] && ok "the capture: applied" || bad "capture: $r"
r=$(q "select (select count(*) from public.payments where business_id = '$B1' and external_payment_id = 'pi_hold1' and amount_minor = $EXP),
          (select kind || ':' || status || ':' || total_minor from public.billing_invoices where stripe_invoice_id = 'zv_signup_pi_hold1'),
          (select count(*) from public.billing_email_intents where business_id = '$B1' and code = 'A1'),
          (select count(*) from public.business_documents where business_id = '$B1' and kind = 'receipt'),
          (select status || ':' || (current_period_end between now() + interval '27 days' and now() + interval '32 days') from public.subscriptions where business_id = '$B1'),
          (select count(*) > 0 from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where p.business_id = '$B1'),
          (select status from public.billing_checkouts where id = '$C'), (select status from public.signup_applications where id = '$AP1')" | tr '|' ' ')
[ "$r" = "1 first:paid:$EXP 1 1 active:true t paid approved" ] && ok "the first period paid: payment, our invoice record and receipt, A1, the subscription's period and allowances" || bad "capture effects: $r"
r=$(q "select body ->> 'customer', body ->> 'default_payment_method', body ->> 'proration_behavior', jsonb_array_length(body -> 'items'),
          abs((body ->> 'billing_cycle_anchor')::bigint - extract(epoch from (select first_renewal_at from public.signup_applications where id = '$AP1'))::bigint) < 2,
          idempotency_key from public.billing_outbox where kind = 'signup_subscription' and local_id = '$AP1'" | tr '|' ' ')
[ "$r" = "cus_hold1 pm_hold1 none 2 t signup-subscription:$AP1" ] && ok "the subscription: the saved card, the plan and add-on prices, its first renewal one period later, no proration" || bad "subscription body: $r"
r=$(evt evt_c3 payment_intent.succeeded "$PI_PAID"); [ "$r" = "applied" ] && [ "$(q "select count(*) from public.billing_outbox where kind = 'signup_subscription'")" = "1" ] \
  && [ "$(q "select count(*) from public.payments where external_payment_id = 'pi_hold1'")" = "1" ] && ok "the same capture again: nothing twice" || bad "capture repeat: $r"
SUBR=$(q "select id from public.billing_outbox where kind = 'signup_subscription'")
q "update public.billing_outbox set status = 'sent', stripe_id = 'sub_hold1', response = '{\"id\": \"sub_hold1\", \"livemode\": false}' where id = '$SUBR';
   select public.zella_stripe_after_signup_subscription(o) from public.billing_outbox o where id = '$SUBR'" > /dev/null
r=$(q "select (select local_kind from public.billing_stripe_links where stripe_id = 'sub_hold1'), (select external_subscription_id from public.subscriptions where business_id = '$B1'),
          (select steps -> 0 ->> 'state' from public.signup_provision_jobs where application_id = '$AP1')" | tr '|' ' ')
[ "$r" = "checkout sub_hold1 done" ] && ok "the subscription is linked to the checkout, step 1 done" || bad "sub linked: $r"

# --- a person's decisions on held sign-ups (fixtures: a hold already recorded)
mkheld() { # user business app-status pi deadline-interval [submit_count]
  q "insert into public.signup_applications (user_id, business_id, status, draft, review, submitted_at, submit_count, hold_payment_intent, hold_amount_minor, held_at, hold_deadline,
        hold_risk_level, hold_card_country, phone_choice, reserved_area_code)
     values ('$1', '$2', '$3', $PLAN, '{\"stale\": false}', case when '$3' in ('submitted', 'changes_requested', 'approved') then now() end, ${6:-1}, '$4', 1000, now() - interval '1 day', now() + interval '$5', 'normal', 'US', 'new', '512');
     insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode, local_kind, local_id, expected_amount_minor) values ('$4', 'payment_intent', '$2', false, 'signup_hold', '$C', 1000)" > /dev/null
}
mkheld "$A2" "$B2" submitted pi_hold2 '5 days'
AP2=$(APP "$A2")
r=$(as "$OWNER" "select public.zella_admin_signup_decide('$AP2', 'decline', null, '{\"reason\": \"identity\"}', null) ->> 'status'" fresh); [ "$r" = "declined" ] && ok "decline" || bad "decline: $r"
r=$(q "select (select count(*) from public.billing_outbox where kind = 'signup_release' and path = '/v1/payment_intents/pi_hold2/cancel'), (select count(*) from public.billing_refunds where business_id = '$B2'),
          (select count(*) from public.platform_emails where code = 'Y4' and business_id = '$B2' and text_body like '%You weren''t charged.%'), (select hold_release_reason from public.signup_applications where id = '$AP2')" | tr '|' ' ')
[ "$r" = "1 0 1 decline" ] && ok "decline releases the hold, refunds nothing, Y4" || bad "decline effects: $r"
CANCEL2='{"id": "pi_hold2", "object": "payment_intent", "status": "canceled", "livemode": false}'
r=$(evt evt_x2 payment_intent.canceled "$CANCEL2"); [ "$r" = "applied" ] && ok "Stripe confirms the release" || bad "cancel: $r"
r=$(q "select status || ':' || (hold_released_at is not null) from public.signup_applications where id = '$AP2'"); [ "$r" = "declined:true" ] && ok "a declined sign-up stays declined, the hold released" || bad "declined cancel: $r"
mkheld "$A3" "$B3" submitted pi_hold3 '5 days'
AP3=$(APP "$A3")
q "update public.platform_settings set value = 'false'::jsonb where key = 'signup_auto_approve_live'" > /dev/null
r=$(as "$OWNER" "select public.zella_admin_signup_decide('$AP3', 'approve', null, null, 'default') ->> 'status'" fresh); [ "$r" = "approved" ] && ok "a person approves" || bad "approve: $r"
r=$(q "select a.decision_source || ':' || (j.approved_by = '$OWNER') || ':' || (select count(*) from public.billing_outbox where idempotency_key = 'signup-capture:pi_hold3')
        from public.signup_applications a join public.signup_provision_jobs j on j.application_id = a.id where a.id = '$AP3'")
[ "$r" = "person:true:1" ] && ok "a person's approval queues the capture too" || bad "person approve: $r"
# the capture refused for good (the hold lapsed): approval kept, pay again (Y5)
CAP3=$(q "select id from public.billing_outbox where idempotency_key = 'signup-capture:pi_hold3'")
q "update public.billing_outbox set status = 'sending', attempts = 1 where id = '$CAP3'" > /dev/null
q "select public.zella_billing_outbox_result('$CAP3', false, null, '{\"status\": 400, \"type\": \"invalid_request_error\", \"code\": \"charge_expired_for_capture\"}'::jsonb, 'invalid_request_error: charge_expired_for_capture', false, false, 1)" > /dev/null
r=$(q "select status || ':' || decision || ':' || hold_release_reason from public.signup_applications where id = '$AP3'")
[ "$r" = "hold_released:approved:hold_lapsed" ] && [ "$(q "select count(*) from public.platform_emails where code = 'Y5' and business_id = '$B3'")" = "1" ] \
  && ok "a lapsed hold after approval: the approval kept, pay again (Y5)" || bad "lapsed: $r"
r=$(q "select steps -> 0 ->> 'state' from public.signup_provision_jobs where application_id = '$AP3'"); [ "$r" = "failed" ] && ok "step 1 failed, nothing else runs" || bad "lapsed step: $r"
r=$(as "$A3" "select public.zella_signup_checkout_status() ->> 'payment'"); [ "$r" = "released" ] && ok "the applicant sees the hold released" || bad "released status: $r"
r=$(as "$A3" "select public.zella_signup_teach_save('hours', '{}', true)"); [ "$r" = "STEP_CLOSED" ] && ok "after a released hold only payment opens" || bad "released gate: $r"

# --- the sweep: day 4, day 5, the deadline, each once; approved holds never released
mkheld "$A4" "$B4" held pi_hold4 '47 hours'
mkheld "$A5" "$B5" submitted pi_hold5 '23 hours'
mkheld "$A6" "$B6" checklist_done pi_hold6 '-1 minutes'
mkheld "$A7" "$B7" approved pi_hold7 '-1 minutes'
q "update public.signup_applications set decision = 'approved' where user_id = '$A7'" > /dev/null
r=$(q "select public.zella_signup_hold_sweep()"); [ "$r" = '{"alerted": 1, "released": 1, "reminded": 1}' ] && ok "the sweep: one reminder, one alert, one release" || bad "sweep: $r"
r=$(q "select public.zella_signup_hold_sweep()"); [ "$r" = '{"alerted": 0, "released": 0, "reminded": 0}' ] && ok "the sweep again: nothing twice" || bad "sweep twice: $r"
r=$(q "select (select count(*) from public.platform_emails where code = 'Y2' and business_id = '$B4'), (select count(*) from public.platform_alerts where kind = 'signup_hold_ending' and business_id = '$B5'),
          (select hold_release_reason from public.signup_applications where user_id = '$A6'), (select count(*) from public.billing_outbox where kind = 'signup_release' and path like '%pi_hold7%')" | tr '|' ' ')
[ "$r" = "1 1 review_timeout 0" ] && ok "Y2 reminder, the owners alerted, released at the deadline, the approved hold kept" || bad "sweep effects: $r"
r=$(evt evt_x6 payment_intent.canceled '{"id": "pi_hold6", "object": "payment_intent", "status": "canceled", "livemode": false}');
r=$(q "select status || ':' || (select count(*) from public.platform_emails where code = 'Y3' and business_id = '$B6') from public.signup_applications where user_id = '$A6'")
[ "$r" = "hold_released:1" ] && ok "released for time: the owner told (Y3), can pay again" || bad "timeout release: $r"
AP6=$(APP "$A6"); q "update public.billing_checkouts set status = 'expired' where id = '$C'" > /dev/null
r=$(as "$A6" "select public.zella_signup_checkout_start('pay-again-123', $EXP) ->> 'status'"); [ "$r" = "preparing" ] && ok "Pay again starts a new checkout" || bad "pay again: $r"
# two workers at once: each action once
for i in 1 2 3 4 5 6; do
  u=5d000000-0000-0000-0000-0000000002${i}0; b=5d000000-0000-0000-0000-0000000003${i}0
  q "insert into auth.users (id, email, invited_at) values ('$u', 'w$i@pipes.test', now());
     insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin) values ('$b', 'Worker Pipe $i', '$IND', 'started', false, 'America/Chicago', 'self_signup')" > /dev/null
  mkheld "$u" "$b" held "pi_w$i" '30 hours'
done
( q "select public.zella_signup_hold_sweep()" > /dev/null ) & ( q "select public.zella_signup_hold_sweep()" > /dev/null ) & wait
r=$(q "select count(*) from public.platform_emails where code = 'Y2' and dedupe_key like 'email:Y2:%pi_w%'"); [ "$r" = "6" ] && ok "two workers at once: six reminders, each once" || bad "two workers: $r"

# --- a hold whose checkout has no recorded agreement: released at once, never captured
q "update public.signup_checkouts set consent_sha256 = null where checkout_id = '$C'" > /dev/null
r=$(evt evt_d1 payment_intent.amount_capturable_updated "$(echo "$PI_OK" | sed 's/pi_hold1/pi_noagree1/')")
[ "$r" = "applied" ] && [ "$(q "select count(*) from public.billing_outbox where idempotency_key = 'signup-release:pi_noagree1'")" = "1" ] \
  && [ "$(q "select held_reason from public.signup_checkouts where checkout_id = '$C'")" = "no_agreement" ] && ok "no agreement recorded: released at once, the owners alerted" || bad "no agreement: $r"
# an object naming another business's checkout: refused
r=$(evt evt_d2 payment_intent.amount_capturable_updated "$(echo "$PI_OK" | sed 's/pi_hold1/pi_other1/' | sed "s/$B1/$B2/")")
[ "$r" = "quarantined" ] && ok "a hold naming our checkout for another business: refused" || bad "other business: $r"

# --- asked for changes on a held sign-up: the hold's checklist gate keeps the approval file's rule (#928 review): a
# checklist row reopens only when its area was asked; Submit stays open (the gate is server only: called with the
# applicant's claims, without the authenticated role, as the checklist functions call it)
su() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "select set_config('request.jwt.claims', $(claims "$1" plain), true)" -c "$2" -c "commit" 2>&1 | pick; }
for i in 1 2; do
  u=5d000000-0000-0000-0000-0000000004${i}0; b=5d000000-0000-0000-0000-0000000005${i}0
  q "insert into auth.users (id, email, invited_at) values ('$u', 'c$i@pipes.test', now());
     insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin) values ('$b', 'Changes Pipe $i', '$IND', 'started', false, 'America/Chicago', 'self_signup')" > /dev/null
  mkheld "$u" "$b" submitted "pi_ch$i" '5 days'
done
AC1=5d000000-0000-0000-0000-000000000410; AC2=5d000000-0000-0000-0000-000000000420; BC1=5d000000-0000-0000-0000-000000000510
r=$(as "$OWNER" "select public.zella_admin_signup_decide('$(APP "$AC1")', 'changes_requested', null, '[\"business_details\"]', null) ->> 'status'" fresh)
[ "$r" = "changes_requested" ] && ok "a person asks a held sign-up for a business change" || bad "ask changes: $r"
r=$(su "$AC1" "select (public.zella_signup_checklist_gate('identity_upload')).status"); [ "$r" = "STEP_CLOSED" ] && ok "held, business only: the ID photo can't be replaced" || bad "held business only id: $r"
r=$(su "$AC1" "select (public.zella_signup_checklist_gate('number')).status"); [ "$r" = "STEP_CLOSED" ] && ok "held, business only: the phone can't be changed" || bad "held business only phone: $r"
r=$(su "$AC1" "select (public.zella_signup_checklist_gate('notifications')).status"); [ "$r" = "STEP_CLOSED" ] && ok "held: notifications are never a reason" || bad "held notifications: $r"
r=$(as "$AC1" "select public.zella_signup_identity_upload_check('$BC1', 'owner_identity')"); [ "$r" = "STEP_CLOSED" ] && ok "held, business only: the upload itself is refused" || bad "held upload: $r"
r=$(su "$AC1" "select (public.zella_signup_checklist_gate('submit')).status"); [ "$r" = "changes_requested" ] && ok "held: Submit stays open while changes are asked" || bad "held submit gate: $r"
r=$(as "$OWNER" "select public.zella_admin_signup_decide('$(APP "$AC2")', 'changes_requested', null, '[\"id_photo\"]', null) ->> 'status'" fresh)
[ "$r" = "changes_requested" ] && ok "a person asks a held sign-up for a new ID photo" || bad "ask id: $r"
r=$(su "$AC2" "select (public.zella_signup_checklist_gate('identity_upload')).status"); [ "$r" = "changes_requested" ] && ok "held, ID asked: the ID photo reopens" || bad "held id asked: $r"
r=$(su "$AC2" "select (public.zella_signup_checklist_gate('number')).status"); [ "$r" = "STEP_CLOSED" ] && ok "held, ID asked: the phone stays closed" || bad "held id asked phone: $r"

# --- the hold's email codes reuse no business, billing or sign-up approval email code (one code, one email)
codes=$(grep -oE "p_code = '[A-Z][0-9]+'" "$F" | grep -oE "[A-Z][0-9]+" | sort -u | tr '\n' ' ')
clash=""; for c in $codes; do
  grep -qE "^\| *$c *\|" "$REPO/docs/BUSINESS_EMAILS.md" "$REPO/docs/BILLING_EMAILS.md" && clash="$clash $c"
  grep -qE "'$c'" "$REPO/sql/zella_email_must.sql" "$REPO/sql/zella_signup_approval.sql" && clash="$clash $c"
done
[ "$codes" = "Y1 Y2 Y3 Y4 " ] && [ -z "$clash" ] && grep -q "'Y5'" "$F" && ok "the hold emails Y1 to Y5 reuse no other email code" || bad "hold codes: $codes clash:$clash"

# --- isolation and rollback in use
r=$("${P[@]}" -c "begin" -c "set local role anon" -c "select public.zella_signup_hold_sweep()" -c "commit" 2>&1 | sed -E 's/^.*ERROR: +(.*)/\1/' | tail -1)
[[ "$r" == *"permission denied"* ]] && ok "anon can't run the sweep" || bad "anon sweep: $r"
r=$(as "$A1" "select public.zella_signup_auto_decide('$AP1')"); [[ "$r" == *"permission denied"* ]] && ok "an applicant can't run the automatic decision" || bad "applicant auto: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_IN_USE" ] && ok "the rollback refuses while sign-ups hold cards" || bad "rollback in use: $r"

echo "passed $passes, failed $fails"
[ "$fails" -eq 0 ]
