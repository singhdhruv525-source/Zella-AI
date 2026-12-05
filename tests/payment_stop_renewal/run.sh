#!/usr/bin/env bash
# The payment stop on the renewal date with automatic payment off (owner decisions D-137, D-136, D-142 of 5 Dec 2026;
# docs/PAYMENTS_ARCHITECTURE.md A8, A17 G-01 and G-04), sql/zella_payment_stop_renewal.sql: the one check
# zella_payment_stop also answers stopped (reason renewal_unpaid, since the renewal moment) for a Stripe subscription
# with automatic payment off (collection_method send_invoice) whose renewal moment has passed while the new plan bill is
# unpaid. Only a paid plan bill moves current_period_end (the Checkout and renewal grants), so the period end passing is
# the bill being unpaid. Automatic payment on is unchanged: it stops only when the charge fails (D-142).
# Checks: before (the defect: not stopped); refuses repeatable read; applies, twice; off and past the renewal: stopped at
# once (active and renewal_due), not before the renewal moment; on, a mode not reported yet, cancelling at period end,
# trial, suspended_dispute, a non-Stripe subscription: not stopped; auto pay on stops only on the failed charge (G-04);
# paying moves the period: not stopped at once; past_due and paused_nonpayment unchanged; enforced only while the switch
# is on; the record (dry run, reason renewal_unpaid); the notice job finds the business and says the bill is unpaid, not
# that a payment failed, once per stop; zella_payment_stop_state gives the reason to members; server only; rollback
# (exact; a record with the new reason keeps the wider check), twice, applies again; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zpb_stop_renewal}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpb_live_tpl}
# the billing chain to sql/zella_stripe_owner_pay.sql first: only its customer.subscription.updated handler records Stripe's
# collection_method, which this file reads (CodeAnt on #691); then the payment stop files R12a, R12d and R12e
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_admin_plans_page zella_pricing_v11 zella_locations zella_location_reservations zella_location_pilot zella_location_lifecycle \
  zella_location_go_live zella_location_book_anyway zella_location_time_zone zella_location_screens zella_location_close_choices \
  zella_location_numbers zella_location_emails zella_location_number_billing zella_plan_limits_closed zella_email_intents_one_queue \
  zella_billing_email_fixes zella_stripe_embedded_checkout zella_stripe_owner_pay zella_extra_line_money_rules \
  zella_payment_stop zella_payment_stop_automations zella_payment_stop_notice
F="$REPO/sql/zella_payment_stop_renewal.sql"; RB="$REPO/sql/rollback/zella_payment_stop_renewal_rollback.sql"
stop() { q "select coalesce(public.zella_payment_stop('$1') ->> '$2', '')"; }
note() { srv "select public.zella_payment_stop_note('$1', '$2') ->> 'enforced'"; }
rec() { q "select coalesce((select mode || '|' || reason || '|' || to_char(stop_since, 'YYYYMMDDHH24MI') from public.payment_stop_events where business_id = '$1'), 'none')"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
fp() { q "select md5(string_agg(x, '|' order by x)) from (
    select md5(pg_get_functiondef(p.oid)) x from pg_proc p where p.oid in (to_regprocedure('public.zella_payment_stop(uuid)'),
      to_regprocedure('public.zella_payment_stop_notify_due(integer)'), to_regprocedure('public.zella_payment_stop_state(uuid)'))
    union all select coalesce(array_to_string(p.proacl, ','), '') from pg_proc p where p.oid in (to_regprocedure('public.zella_payment_stop(uuid)'),
      to_regprocedure('public.zella_payment_stop_notify_due(integer)'), to_regprocedure('public.zella_payment_stop_state(uuid)'))
    union all select conname || pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.payment_stop_events'::regclass
    union all select indexname || indexdef from pg_indexes where tablename = 'subscriptions'
    union all select 'archive:' || signature || definition_md5 from public.zella_function_archive where migration = 'zella_payment_stop_renewal') s"; }
mk() { q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$1', '$2', (select id from public.industries where slug = 'beauty-salon'), 'active', '+1512555$3', 'America/Chicago')" > /dev/null; }
sub() { # business, status, provider, collection_method ('' = not reported), period end (from now), [cancel at period end]
  local m='{}'; [ -n "$4" ] && m="{\"collection_method\":\"$4\"}"; [ -n "${6:-}" ] && m="{\"collection_method\":\"$4\",\"cancel_at_period_end\":true}"
  q "insert into public.subscriptions (business_id, status, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', '$2', nullif('$3', ''), case when '$3' = 'stripe' then 'sub_' || left('$1', 8) || right('$1', 4) end,
             now() + interval '$5' - interval '30 days', now() + interval '$5', '$m'::jsonb)" > /dev/null || bad "sub $1"
}
B2=ca000000-0000-0000-0000-0000000000e2; B3=ca000000-0000-0000-0000-0000000000e3; B4=ca000000-0000-0000-0000-0000000000e4
B5=ca000000-0000-0000-0000-0000000000e5; B6=ca000000-0000-0000-0000-0000000000e6; B7=ca000000-0000-0000-0000-0000000000e7
B8=ca000000-0000-0000-0000-0000000000e8; B9=ca000000-0000-0000-0000-0000000000e9
mk $B2 'Test Two Salon' 0112; mk $B3 'Test Three Salon' 0113; mk $B4 'Test Four Salon' 0114; mk $B5 'Test Five Salon' 0115
mk $B6 'Test Six Salon' 0116; mk $B7 'Test Seven Salon' 0117; mk $B8 'Test Eight Salon' 0118; mk $B9 'Test Nine Salon' 0119
sub "$A" active stripe send_invoice '-10 minutes'           # off, renewal passed, unpaid
sub "$B" active stripe charge_automatically '-10 minutes'   # on, renewal passed (Stripe is charging)
sub "$C" active stripe send_invoice '2 days'                # off, renewal not yet
sub "$S" active stripe '' '-10 minutes'                     # mode not reported yet (Checkout charges automatically)
sub "$B2" renewal_due stripe send_invoice '-1 hour'         # off, marked renewal due by the old daily job
sub "$B3" active stripe send_invoice '-1 hour' cancel       # off, cancelling at period end
sub "$B4" trial stripe send_invoice '-1 hour'
sub "$B5" suspended_dispute stripe send_invoice '-1 hour'
sub "$B6" active '' send_invoice '-1 hour'                  # not a Stripe subscription
q "insert into public.subscriptions (business_id, status, past_due_since) values ('$B7', 'past_due', now() - interval '1 hour'), ('$B8', 'paused_nonpayment', now() - interval '6 days')" > /dev/null
OWN=${U}8; STF=ca000000-0000-0000-0000-000000000010
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'own@aiphone.test', now()), ('$STF', 'stf@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWN', 'owner', 'active'), ('$A', '$STF', 'staff', 'active')" > /dev/null
switch false
as_member() { "${P[@]}" -c "set role authenticated" -c "select set_config('request.jwt.claims', '{\"sub\": \"$1\", \"role\": \"authenticated\"}', false)" -c "$2" 2>&1 | grep -v '^CONTEXT\|^PL/pgSQL\|^SQL ' | tail -1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/'; }

# ---- before: the defect (D-137)
[ "$(stop "$A" stopped)" = false ] && ok "before: auto pay off, renewal passed, bill unpaid: not stopped (the defect)" || bad "before $(stop "$A" stopped)"
[ -f "$F" ] || { bad "sql/zella_payment_stop_renewal.sql does not exist yet"; finish; exit 1; }
FP0=$(fp)
# CodeAnt on #691 (P1): the stop reads collection_method, which only the owner-pay handler records. With an older handler
# (the one owner-pay archived) the file refuses, changing nothing, so auto pay off can't silently never stop
CSU='public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'
CSU_DEF=$(q "select pg_get_functiondef('$CSU'::regprocedure)")
q "do \$\$ begin execute (select definition from public.zella_function_archive where migration = 'zella_stripe_owner_pay' and signature = '$CSU'); end \$\$" > /dev/null || bad "old handler"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*zella_stripe_owner_pay* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "refuses while the subscription handler does not record collection_method (apply owner-pay first), changing nothing" || bad "handler prerequisite: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
# CodeAnt round 2 on #691: only an exact handler version that writes it counts, never the text in a comment
q "do \$\$ begin execute replace((select definition from public.zella_function_archive where migration = 'zella_stripe_owner_pay' and signature = '$CSU'), 'AS \$function\$', 'AS \$function\$ /* ''collection_method'' is only mentioned here */'); end \$\$" > /dev/null || bad "comment handler"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*zella_stripe_owner_pay* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "a handler that only mentions collection_method (in a comment) is refused too: exact versions only" || bad "comment handler accepted"
q "$CSU_DEF" > /dev/null || bad "handler put back"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$FP0" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
FP1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again, changing nothing (DB-2)" || bad "second apply"

# ---- the check (D-137)
[ "$(stop "$A" stopped)/$(stop "$A" reason)/$(stop "$A" enforced)" = "true/renewal_unpaid/false" ] \
  && ok "auto pay off, renewal passed, bill unpaid: stopped at once (renewal_unpaid); a dry run while the switch is off" || bad "A $(stop "$A" reason)"
[ "$(q "select (public.zella_payment_stop('$A') ->> 'since')::timestamptz = current_period_end from public.subscriptions where business_id = '$A'")" = t ] \
  && ok "since is the renewal moment" || bad "since"
[ "$(stop "$B2" stopped)/$(stop "$B2" reason)" = "true/renewal_unpaid" ] && ok "the same when the old daily job marked it renewal_due" || bad "B2"
[ "$(stop "$C" stopped)" = false ] && ok "auto pay off before the renewal moment: not stopped (the early bill can be paid then, D-138)" || bad "C"
[ "$(stop "$B" stopped)" = false ] && ok "auto pay on, renewal passed: not stopped while Stripe charges (D-136, D-142)" || bad "B"
[ "$(stop "$S" stopped)" = false ] && ok "a mode Stripe hasn't reported yet is auto pay on: not stopped" || bad "S"
[ "$(stop "$B3" stopped)/$(stop "$B4" stopped)/$(stop "$B5" stopped)/$(stop "$B6" stopped)" = "false/false/false/false" ] \
  && ok "cancelling at period end, trial, suspended_dispute and a non-Stripe subscription: not stopped by this rule" || bad "others"
[ "$(stop "$B7" reason)/$(stop "$B8" reason)/$(stop "$B9" stopped)" = "past_due/paused_nonpayment/false" ] && ok "past_due and paused_nonpayment unchanged; no subscription not stopped" || bad "old reasons"
[ "$(stop "$B" reason)" = "" ] && ok "no reason when not stopped" || bad "reason"

# ---- G-04 / D-142: auto pay on stops on the failed charge, never at the renewal moment
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$B'" > /dev/null
[ "$(stop "$B" stopped)/$(stop "$B" reason)" = "true/past_due" ] && ok "auto pay on: the stop starts when the charge fails (invoice.payment_failed makes it past_due), D-142" || bad "B failed"
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$B'" > /dev/null

# ---- the record and the switch
[ "$(note "$A" calls)" = false ] && [[ "$(rec "$A")" == dry_run\|renewal_unpaid\|* ]] && ok "the record: a dry run with reason renewal_unpaid" || bad "record $(rec "$A")"
switch true
[ "$(stop "$A" enforced)/$(stop "$C" enforced)" = "true/false" ] && ok "enforced only while payment_stop_live is on, and only for the stopped business" || bad "enforced"
[ "$(as_member "$OWN" "select public.zella_payment_stop_state('$A') ->> 'reason'")" = renewal_unpaid ] \
  && [ "$(as_member "$STF" "select public.zella_payment_stop_state('$A') ->> 'paused'")" = true ] && ok "zella_payment_stop_state gives an owner the reason, staff the pause" || bad "state"
# D-152: staff (and managers and viewers) see the pause, never its reason, renewal_unpaid included
[ "$(as_member "$STF" "select coalesce(public.zella_payment_stop_state('$A') ->> 'reason', 'none')")" = none ] && ok "staff get no reason (D-152)" || bad "staff reason: $(as_member "$STF" "select public.zella_payment_stop_state('$A') ->> 'reason'")"
[ "$(as_member "$OWN" "select public.zella_payment_stop_state('$B') ->> 'paused'")" = NOT_ALLOWED ] && ok "another business's state is refused (TEN-3)" || bad "state cross"

# ---- the notice job
N=$(srv "select public.zella_payment_stop_notify_due(50)")
T=$(q "select title || ' ' || coalesce(body, '') from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped' and user_id = '$OWN'")
[ -n "$T" ] && [[ "$T" == *"unpaid"* ]] && [[ "$T" != *"payment failed"* ]] && ok "the notice job finds the unpaid renewal and says the bill is unpaid, not that a payment failed" || bad "notice: $T ($N)"
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$A' and mode = 'sent' and stop_since = (select current_period_end from public.subscriptions where business_id = '$A')")" = 1 ] \
  && ok "one notice for this stop, keyed on the renewal moment" || bad "notice row"
C1=$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped'")
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[ "$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped'")" = "$C1" ] && ok "never told twice for the same stop (AUT-3)" || bad "twice"
[ "$(q "select count(*) from public.payment_stop_notices where business_id in ('$B', '$C', '$S', '$B3', '$B4', '$B5', '$B6')")" = 0 ] && ok "nobody else is told" || bad "others told"
T7=$(q "select title from public.staff_notifications where business_id = '$B7' and kind = 'payment_stopped' limit 1")
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$B7'")" = 1 ] && ok "a failed payment is still found by the job" || bad "B7 $T7"

# ---- the batch isn't filled by rows the one check rejects (cancelling at period end), CodeAnt nitpick
B10=ca000000-0000-0000-0000-0000000000ea; mk $B10 'Test Ten Salon' 0120
sub "$B10" active stripe send_invoice '-5 minutes'
q "insert into public.business_members (business_id, user_id, role, status) values ('$B10', '$OWN', 'owner', 'active')" > /dev/null
srv "select public.zella_payment_stop_notify_due(1)" > /dev/null
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$B10'")" = 1 ] \
  && ok "with a batch of 1, a cancelling row the check rejects doesn't hold back a newer unpaid renewal" || bad "starved"
# ---- Stripe later marks the unpaid renewal past due: the same stop, never a second "payment failed" notice (NN-11)
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$B10'" > /dev/null
[ "$(stop "$B10" reason)" = renewal_unpaid ] && [ "$(q "select (public.zella_payment_stop('$B10') ->> 'since')::timestamptz = current_period_end from public.subscriptions where business_id = '$B10'")" = t ] \
  && ok "auto pay off, the unpaid renewal turned past_due by Stripe: still renewal_unpaid since the renewal moment" || bad "B10 $(stop "$B10" reason)"
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[ "$(q "select count(*) from public.staff_notifications where business_id = '$B10' and kind = 'payment_stopped'")/$(q "select count(*) from public.staff_notifications where business_id = '$B10' and title like '%payment failed%'")" = "1/0" ] \
  && [ "$(q "select count(*) from public.payment_stop_notices where business_id = '$B10'")" = 1 ] && ok "no second notice, and never 'payment failed', for that stop" || bad "B10 second notice"
q "update public.subscriptions set status = 'past_due', past_due_since = now(), current_period_end = now() + interval '20 days' where business_id = '$B10'" > /dev/null
[ "$(stop "$B10" reason)" = past_due ] && ok "auto pay off, a bill past due inside the period (not the renewal): past_due as before" || bad "B10 mid $(stop "$B10" reason)"
# ---- paying ends it at once (the renewal grant moves the period)
q "update public.subscriptions set current_period_start = current_period_end, current_period_end = current_period_end + interval '30 days' where business_id = '$A'" > /dev/null
[ "$(stop "$A" stopped)" = false ] && ok "paid: the period moves and the stop ends at once (D-136)" || bad "paid"

# ---- server only
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_payment_stop('$A')" 2>&1)" == *"permission denied"* ]] && ok "a signed in session can't run the check (SEC-7)" || bad "auth"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_payment_stop_notify_due(1)" 2>&1)" == *"permission denied"* ]] && ok "a signed out caller can't run the job" || bad "anon"

# ---- end to end: Stripe's customer.subscription.updated, through the real handler, turns auto pay off, and the stop
# follows it (CodeAnt on #691: the checks above seed collection_method directly)
BE=ca000000-0000-0000-0000-0000000000fe; mk $BE 'Test Event Salon' 0199
q "insert into public.subscriptions (business_id, status, provider, external_subscription_id, current_period_start, current_period_end, metadata)
   values ('$BE', 'active', 'stripe', 'sub_test_event', now() - interval '30 days', now() - interval '10 minutes', '{}'::jsonb)" 2>&1 | grep -m1 ERROR && bad "e2e subscription"
SID=$(q "select external_subscription_id from public.subscriptions where business_id = '$BE'")
q "select public.zella_stripe_link_add('$SID', 'subscription', '$BE', false, 'checkout', null, null)" > /dev/null || bad "link"
[ "$(stop "$BE" stopped)" = false ] && ok "end to end: auto pay not reported yet, renewal passed: not stopped" || bad "e2e before: $(q "select public.zella_payment_stop('$BE')::text || ' ' || (select status || ' ' || coalesce(past_due_since::text, '-') || ' ' || metadata::text from public.subscriptions where business_id = '$BE')")"
R=$(q "select public.zella_stripe_on_customer_subscription_updated(jsonb_populate_record(null::public.billing_events, jsonb_build_object('event_created_at', now())),
       jsonb_build_object('id', '$SID', 'status', 'active', 'collection_method', 'send_invoice', 'days_until_due', 3, 'cancel_at_period_end', false, 'items', jsonb_build_object('data', '[]'::jsonb)))")
[ "$(q "select metadata ->> 'collection_method' from public.subscriptions where business_id = '$BE'")/$(stop "$BE" reason)" = "send_invoice/renewal_unpaid" ] \
  && ok "end to end: the handler records auto pay off from Stripe's event, and the stop follows it (renewal_unpaid)" || bad "e2e: $R / $(stop "$BE" reason)"

# ---- rollback
switch false
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fp); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fp)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(stop "$B2" stopped)" = false ] && [ "$(q "select count(*) from public.payment_stop_events where reason = 'renewal_unpaid'")" -ge 1 ] \
  && [[ "$(q "select pg_get_constraintdef(oid) from pg_constraint where conname = 'payment_stop_events_reason_check'")" == *renewal_unpaid* ]] \
  && ok "rollback with renewal_unpaid records: the functions go back, the records and the wider check are kept (DB-4)" || bad "rollback with rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again over that" || bad "reapply 1"
q "delete from public.payment_stop_events where reason = 'renewal_unpaid'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback restores the state before exactly (DB-4)" || bad "rollback exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback again changes nothing" || bad "rollback twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again after the rollback" || bad "reapply 2"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
FPD=$(fp)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$FPD" ] && ok "apply refuses a changed function, changing nothing (DB-3)" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$FPD" ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rollback"
"${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" > /dev/null
"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1
finish
