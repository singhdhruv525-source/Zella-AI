#!/usr/bin/env bash
# The payment stop's words about calls are true only when calls are really forwarded (owner decisions D-76, D-126;
# docs/PAYMENTS_ARCHITECTURE.md A17 G-37; rules NN-11, ARC-7, TEN-3, TEN-14), sql/zella_payment_stop_fallback.sql:
# zella_payment_stop_state answers has_fallback_number (true only when the call gate forwards the business's calls to
# its own number; false when the call ends politely; null when not paused or a dry run), and the stop notification says
# calls are forwarded only then.
# Checks: before (the defect: no field; the notice says "forwarded" with no number); refuses repeatable read; applies,
# twice; a valid number: true; no number, a number that rings back into Zella Voice, the line that forwards to Zella
# Voice: false; not stopped and the dry run: null; two locations (a number changed at one location only; every called
# number of the business gets the same gate answer); the answer agrees with what each call does; the notice words both
# ways (renewal_unpaid and past_due); members only, another business refused, signed out refused; rollback exact, twice,
# applies again; drift refused both ways; the earlier file's rollback refuses while this one is applied.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zpb_stop_fallback}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpb_live_tpl}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_locations zella_payment_stop zella_payment_stop_calls zella_payment_stop_automations \
  zella_payment_stop_notice zella_payment_stop_renewal
F="$REPO/sql/zella_payment_stop_fallback.sql"; RB="$REPO/sql/rollback/zella_payment_stop_fallback_rollback.sql"
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
fp() { q "select md5(string_agg(x, '|' order by x)) from (
    select md5(pg_get_functiondef(p.oid)) x from pg_proc p where p.oid in (to_regprocedure('public.zella_payment_stop_notify_due(integer)'),
      to_regprocedure('public.zella_payment_stop_state(uuid)'))
    union all select coalesce(array_to_string(p.proacl, ','), '') from pg_proc p where p.oid in (to_regprocedure('public.zella_payment_stop_notify_due(integer)'),
      to_regprocedure('public.zella_payment_stop_state(uuid)'))
    union all select 'archive:' || signature || definition_md5 from public.zella_function_archive where migration = 'zella_payment_stop_fallback') s"; }
mk() { q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$1', '$2', (select id from public.industries where slug = 'beauty-salon'), 'active', '+1512555$3', 'America/Chicago')" > /dev/null; }
agent() { q "with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$1', 'Receptionist', true, 'receptionist') returning id)
     insert into public.ai_agent_configs (agent_id, business_id) select id, '$1' from a" > /dev/null || bad "agent $1"; }
fallback() { q "update public.ai_agent_configs c set escalation_rules = coalesce(c.escalation_rules, '{}'::jsonb) || jsonb_build_object('fallback_number', '$2') from public.ai_agents a where a.id = c.agent_id and a.business_id = '$1'" > /dev/null; }
pastdue() { q "insert into public.subscriptions (business_id, status, past_due_since) values ('$1', 'past_due', now() - interval '1 hour')" > /dev/null || bad "sub $1"; }
as_member() { "${P[@]}" -c "set role authenticated" -c "select set_config('request.jwt.claims', '{\"sub\": \"$1\", \"role\": \"authenticated\"}', false)" -c "$2" 2>&1 | grep -v '^CONTEXT\|^PL/pgSQL\|^SQL ' | tail -1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/'; }
st() { as_member "$OWN" "select coalesce(public.zella_payment_stop_state('$1') ->> '$2', 'null')"; }
haskey() { as_member "$OWN" "select public.zella_payment_stop_state('$1') ? 'has_fallback_number'"; }
call() { srv "select public.zella_assistant_for_call('$1', null, 'call-$RANDOM') ->> 'outcome'"; }
title() { q "select coalesce((select title from public.staff_notifications where business_id = '$1' and kind = 'payment_stopped' and user_id = '$OWN'), 'none')"; }

# A: past due, a valid number. B: past due, no number. B2: the number is a Zella Voice number (would loop).
# B3: the number is the business line that forwards to Zella Voice (would loop). C: not stopped, with a number.
# B4: auto pay off and the renewal passed (renewal_unpaid), a valid number. B5: renewal_unpaid, no number.
# L: two locations, a fallback changed at the second location only; the business itself has none.
# M: two locations, the business's number; the second location changed nothing.
B2=ca000000-0000-0000-0000-0000000000f2; B3=ca000000-0000-0000-0000-0000000000f3; B4=ca000000-0000-0000-0000-0000000000f4
B5=ca000000-0000-0000-0000-0000000000f5; L=ca000000-0000-0000-0000-0000000000f6; M=ca000000-0000-0000-0000-0000000000f7
mk $B2 'Test Two Salon' 0112; mk $B3 'Test Three Salon' 0113; mk $B4 'Test Four Salon' 0114; mk $B5 'Test Five Salon' 0115
mk $L 'Test Lake Salon' 0116; mk $M 'Test Mill Salon' 0117
for b in "$A" "$B" "$B2" "$B3" "$C" "$B4" "$B5" "$L" "$M"; do agent "$b"; done
fallback "$A" "+15125550999"; fallback "$B2" "+15125550201"; fallback "$B3" "+15125550913"; fallback "$C" "+15125550997"
fallback "$B4" "+15125550996"; fallback "$M" "+15125550995"
q "update public.businesses set setup_data = jsonb_build_object('integrations', jsonb_build_object('phone', jsonb_build_object('forward_from', '+15125550913'))) where id = '$B3'" > /dev/null
for b in "$A" "$B" "$B2" "$B3" "$L" "$M"; do pastdue "$b"; done
q "insert into public.subscriptions (business_id, status) values ('$C', 'active')" > /dev/null
for b in "$B4" "$B5"; do
  q "insert into public.subscriptions (business_id, status, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$b', 'active', 'stripe', 'sub_test_' || right('$b', 4), now() - interval '30 days' - interval '10 minutes', now() - interval '10 minutes',
             '{\"collection_method\":\"send_invoice\"}'::jsonb)" > /dev/null || bad "stripe sub $b"
done
# two locations each for L and M, each with its own number (TEN-14)
for b in "$L" "$M"; do
  q "insert into public.locations (business_id, name, status) values ('$b', 'Second location', 'active')" > /dev/null || bad "location $b"
done
q "insert into public.business_phone_numbers (business_id, e164, label, status, location_id) values
     ('$L', '+15125550261', 'Main', 'active', (select id from public.locations where business_id = '$L' and is_main)),
     ('$L', '+15125550262', 'Second', 'active', (select id from public.locations where business_id = '$L' and not is_main)),
     ('$M', '+15125550271', 'Main', 'active', (select id from public.locations where business_id = '$M' and is_main)),
     ('$M', '+15125550272', 'Second', 'active', (select id from public.locations where business_id = '$M' and not is_main))" > /dev/null || bad "location numbers"
q "insert into public.location_settings (business_id, location_id, setting_key, value)
     select '$L', id, 'transfers', '{\"fallback_number\": \"+15125550994\"}'::jsonb from public.locations where business_id = '$L' and not is_main" > /dev/null || bad "location setting"
OWN=${U}8; STF=ca000000-0000-0000-0000-000000000010; OTH=ca000000-0000-0000-0000-000000000011
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'own@aiphone.test', now()), ('$STF', 'stf@aiphone.test', now()), ('$OTH', 'oth@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status)
     select b, '$OWN', 'owner', 'active' from unnest(array['$A', '$B', '$B2', '$B3', '$C', '$B4', '$B5', '$L', '$M']::uuid[]) b;
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$STF', 'staff', 'active'), ('$B', '$OTH', 'owner', 'active')" > /dev/null || bad members
switch true

# ---- before: the defect (G-37)
[ "$(haskey "$B")" = f ] && ok "before: the stop answer can't say whether calls are forwarded (the defect)" || bad "before key $(haskey "$B")"
[ -f "$F" ] || { bad "sql/zella_payment_stop_fallback.sql does not exist yet"; finish; exit 1; }
FP0=$(fp)
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$FP0" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
FP1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again, changing nothing (DB-2)" || bad "second apply"

# ---- the answer (D-76, D-126)
[ "$(st "$A" paused)/$(st "$A" has_fallback_number)" = "true/true" ] && ok "paused with a valid number: has_fallback_number true" || bad "A $(st "$A" has_fallback_number)"
[ "$(st "$B" paused)/$(st "$B" has_fallback_number)" = "true/false" ] && ok "paused with no number: false" || bad "B $(st "$B" has_fallback_number)"
[ "$(st "$B2" has_fallback_number)" = false ] && ok "a number that is a Zella Voice number (would ring back here): false" || bad "B2"
[ "$(st "$B3" has_fallback_number)" = false ] && ok "the business line that forwards to Zella Voice (would loop): false" || bad "B3"
[ "$(st "$C" paused)/$(st "$C" has_fallback_number)" = "false/null" ] && ok "not paused: null, nothing claimed" || bad "C $(st "$C" has_fallback_number)"
[ "$(st "$B4" reason)/$(st "$B4" has_fallback_number)/$(st "$B5" has_fallback_number)" = "renewal_unpaid/true/false" ] \
  && ok "the unpaid renewal (renewal_unpaid) the same way: true with a number, false without" || bad "renewal $(st "$B4" has_fallback_number)/$(st "$B5" has_fallback_number)"
[ "$(as_member "$STF" "select public.zella_payment_stop_state('$A') ->> 'has_fallback_number'")" = true ] && ok "staff read it too (every member, no money details)" || bad "staff"

# ---- locations (TEN-14): every called number of the business is answered the same way
[ "$(st "$L" has_fallback_number)" = false ] && [ "$(call +15125550261)/$(call +15125550262)" = "closed/closed" ] \
  && ok "two locations, a number changed at one location only: false, and both locations' calls end politely (the stop forwards only to the business's number)" \
  || bad "L $(st "$L" has_fallback_number) $(call +15125550261)/$(call +15125550262)"
[ "$(st "$M" has_fallback_number)" = true ] && [ "$(call +15125550271)/$(call +15125550272)" = "forward/forward" ] \
  && ok "two locations, the business's number: true, and both locations' calls are forwarded" || bad "M $(st "$M" has_fallback_number) $(call +15125550271)/$(call +15125550272)"
[ "$(call +15125550201)/$(st "$A" has_fallback_number)" = "forward/true" ] && [ "$(call +15125550202)/$(st "$B" has_fallback_number)" = "closed/false" ] \
  && ok "the answer agrees with what each call does (ARC-7: the call gate's own number)" || bad "agree"

# ---- the dry run: nothing is claimed
switch false
[ "$(st "$A" paused)/$(st "$A" has_fallback_number)" = "false/null" ] && ok "switch off (a dry run): null" || bad "dry $(st "$A" has_fallback_number)"
switch true

# ---- the notice words (NN-11)
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[[ "$(title "$A")" == *"forwarded to your own phone"* ]] && ok "the notice says calls are forwarded when they are" || bad "notice A: $(title "$A")"
TB=$(title "$B"); [ "$TB" != none ] && [[ "$TB" != *forwarded* ]] && [[ "$TB" == *"not answering calls"* ]] && [[ "$TB" == *"payment failed"* ]] \
  && ok "no number: the notice never says forwarded; it says calls aren't answered" || bad "notice B: $TB"
TB5=$(title "$B5"); [[ "$TB5" != *forwarded* ]] && [[ "$TB5" == *unpaid* ]] && [[ "$TB5" != *"payment failed"* ]] \
  && [[ "$(title "$B4")" == *"unpaid"*"forwarded to your own phone"* ]] && ok "the unpaid renewal the same way, never saying a payment failed" || bad "notice renewal: $TB5 / $(title "$B4")"
[ "$(title "$B2")" != none ] && [[ "$(title "$B2")" != *forwarded* ]] && ok "a number that would loop is no number in the notice either" || bad "notice B2: $(title "$B2")"

# ---- who can read it (TEN-3)
[ "$(as_member "$OTH" "select public.zella_payment_stop_state('$A') ->> 'has_fallback_number'")" = NOT_ALLOWED ] && ok "another business's owner is refused (TEN-3)" || bad "cross"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_payment_stop_state('$A')" 2>&1)" == *"permission denied"* ]] && ok "a signed out caller can't read it" || bad "anon"

# ---- rollback
"${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_renewal_rollback.sql" > /dev/null 2>&1
[ "$(fp)" = "$FP1" ] && ok "the earlier file's rollback refuses while this file is applied (rolled back in reverse order)" || bad "renewal rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback restores the state before exactly (DB-4)" || bad "rollback exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback again changes nothing" || bad "rollback twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again after the rollback" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_payment_stop_state(uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
FPD=$(fp)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$FPD" ] && ok "apply refuses a changed function, changing nothing (DB-3)" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$FPD" ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rollback"
"${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" > /dev/null
"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1
finish
