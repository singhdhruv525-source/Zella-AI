#!/usr/bin/env bash
# The failed payment stop, part R12d (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; D-123, D-125; option C
# from the main session), sql/zella_payment_stop_automations.sql: zella_message_only also answers yes while a business
# is stopped for a failed payment and payment_stop_live is on, so texts, emails, callbacks and follow-up calls are
# refused or skipped as message only, never dropped; counted in payment_stop_events (automations); a dry run while off.
# Checks: before (a stopped business's texts still pass the message only check, the gap); refuses repeatable read;
# applies, twice (one archived version); while off: nothing changes, counted as a dry run; while on: the stopped
# business's text and email are refused (message_only), another business's aren't, a business in message only still
# is; zella_payment_stop_state: the business's members and admins only, paused only while on; paying ends it at once;
# R12a's rollback refuses while it's used; rollback restores live switches' version exactly (language, volatility,
# grants), twice; applies again; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr12_payauto}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop
F="$REPO/sql/zella_payment_stop_automations.sql"; RB="$REPO/sql/rollback/zella_payment_stop_automations_rollback.sql"
LS=176ea134ef1067b01619d89c5ff4decd
mo() { q "select md5(pg_get_functiondef('public.zella_message_only(uuid)'::regprocedure))"; }
only() { q "select public.zella_message_only('$1')"; }
sms() { srv "select public.zella_prepare_sms('$1', null, 'test') ->> 'reason'"; }
email() { srv "select public.zella_prepare_email('$1', null, 'test') ->> 'reason'"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
autos() { q "select coalesce((select counts #>> '{$1,automations}' from public.payment_stop_events where business_id = '$A'), '0')"; }
state() { "${P[@]}" -c "set request.jwt.claims to '{\"sub\": \"$1\", \"role\": \"authenticated\"}'" -c "set role authenticated" -c "select public.zella_payment_stop_state('$A') ->> '$2'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL\|^CONTEXT' | tail -1; }
MA=${U}8; MB=${U}9
q "insert into auth.users (id, email, invited_at) values ('$MA', 'a@aiphone.test', now()), ('$MB', 'b@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MA', 'staff', 'active'), ('$B', '$MB', 'owner', 'active');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'), ('$B', 'active', null);
   insert into public.business_message_only (business_id, reason, set_by) values ('$C', 'Test message only', '${U}1')" > /dev/null || { bad fixtures; finish; exit 1; }
switch true
[ "$(only "$A")" = f ] && [ "$(sms "$A")" != message_only ] && ok "before: a stopped business's texts pass the message only check with the switch on (the gap)" || bad "before"
switch false
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mo)" = "$LS" ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mo)" != "$LS" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(mo)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mo)" = "$M1" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_automations'")" = 1 ] && ok "applies again; live switches' version archived once" || bad "twice"
# off: a dry run
[ "$(only "$A")/$(sms "$A")" != "t/message_only" ] && [ "$(only "$A")" = f ] && [ "$(autos dry_run)" -ge 1 ] && ok "while off: nothing changes for the stopped business, counted as a dry run" || bad "off $(autos dry_run)"
[ "$(state "$MA" paused)" = false ] && ok "while off: its members see no pause" || bad "state off"
# on
switch true
[ "$(sms "$A")/$(email "$A")" = "message_only/message_only" ] && ok "while on: the stopped business's text and email are refused (message_only)" || bad "on $(sms "$A") $(email "$A")"
[ "$(autos stopped)" -ge 2 ] && ok "each check is counted as stopped" || bad "count stopped"
[ "$(sms "$B")" != message_only ] && [ "$(only "$B")" = f ] && ok "another business isn't affected" || bad "B"
[ "$(only "$C")" = t ] && [ "$(sms "$C")" = message_only ] && ok "a business in message only still is" || bad "C"
# CodeAnt on #682: a business both in message only and stopped for payment still has each check counted
q "insert into public.subscriptions (business_id, status, past_due_since) values ('$C', 'past_due', now() - interval '1 hour')" > /dev/null
CB=$(q "select coalesce((select counts #>> '{stopped,automations}' from public.payment_stop_events where business_id = '$C'), '0')")
[ "$(only "$C")" = t ] && [ "$(q "select coalesce((select counts #>> '{stopped,automations}' from public.payment_stop_events where business_id = '$C'), '0')")" = "$((CB + 1))" ] \
  && ok "in message only and stopped: still refused, and the check is counted for the payment stop" || bad "both: $(q "select counts::text from public.payment_stop_events where business_id = '$C'")"
[ "$(state "$MA" paused)" = true ] && [ -n "$(state "$MA" since)" ] && ok "its member reads the pause and since when (any role)" || bad "state on"
[ "$(state "$MB" paused)" = NOT_ALLOWED ] && ok "another business's member can't read it (TEN-3)" || bad "state other"
# main for #683's banner words: the reason, from the one check, to the business's own members only (TEN-3)
# D-152 (owner): staff, managers and viewers of a paused business see no billing details: the pause, never its reason;
# owners and admins (and Zella Voice admins) get the reason
for r in owner admin manager viewer; do
  q "insert into auth.users (id, email, invited_at) select gen_random_uuid(), '$r@aiphone.test', now() where not exists (select 1 from auth.users where email = '$r@aiphone.test');
     insert into public.business_members (business_id, user_id, role, status) select '$A', id, '$r', 'active' from auth.users where email = '$r@aiphone.test' on conflict do nothing" > /dev/null || bad "seed $r"
done
uid() { q "select id from auth.users where email = '$1@aiphone.test'"; }
[ "$(state "$MA" paused)/$(state "$MA" reason)" = "true/" ] && ok "staff: paused, no reason (D-152)" || bad "staff reason: $(state "$MA" reason)"
R=""; for r in manager viewer; do R="$R$(state "$(uid $r)" paused)/$(state "$(uid $r)" reason);"; done
[ "$R" = "true/;true/;" ] && ok "manager and viewer: paused, no reason (D-152)" || bad "manager/viewer: $R"
[ "$(state "$(uid owner)" reason)|$(state "$(uid admin)" reason)" = "past_due|past_due" ] && ok "owner and admin read the reason (past_due) while paused" || bad "owner/admin reason: $(state "$(uid owner)" reason)|$(state "$(uid admin)" reason)"
[ "$(state "$MB" reason)" = NOT_ALLOWED ] && ok "a member of another business never gets this business's reason" || bad "reason other: $(state "$MB" reason)"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_payment_stop_state('$A')" 2>&1)" == *"permission denied"* ]] && ok "signed out can't" || bad "anon"
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_message_only('$A')" 2>&1)" == *"permission denied"* ]] && ok "zella_message_only stays server only" || bad "mo grants"
# paid
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
[ "$(only "$A")" = f ] && [ "$(sms "$A")" != message_only ] && [ "$(state "$MA" paused)" = false ] && ok "paid: automations run again at once" || bad "paid"
[ "$(state "$(uid owner)" reason)" = "" ] && ok "paid: no reason given once it isn't paused" || bad "reason after paid: $(state "$(uid owner)" reason)"
# rollback
switch false
[[ "$("${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_rollback.sql" 2>&1)" == *ROLLBACK_IN_USE*zella_message_only* ]] && ok "R12a's rollback refuses while zella_message_only asks its check" || bad "R12a rb"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mo)" = "$M1" ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(mo); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(mo)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mo)" = "$LS" ] && [ "$(q "select provolatile::text || has_function_privilege('authenticated', 'public.zella_message_only(uuid)', 'execute')::text from pg_proc where proname = 'zella_message_only'")" = sfalse ] \
  && [ "$(q "select to_regprocedure('public.zella_payment_stop_state(uuid)') is null")" = t ] && ok "rollback restores live switches' version exactly (stable, server only) and drops the state read" || bad "rb $(mo)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mo)" = "$LS" ] && ok "rollback twice" || bad "rb twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mo)" = "$M1" ] && ok "applies again" || bad "reapply"
# CodeAnt on #682 (P2): the archived zella_message_only missing while this file's version is installed: the rollback
# refuses, changing nothing (it never drops the state read and leaves R12d's message_only behind)
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_automations'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(mo)" = "$M1" ] && [ "$(q "select to_regprocedure('public.zella_payment_stop_state(uuid)') is not null")" = t ] \
  && ok "rollback refuses when the archived zella_message_only is missing, changing nothing" || bad "rb archive missing: $(mo)"
q "update public.zella_function_archive set migration = 'zella_payment_stop_automations' where migration = 'zpl2_hidden'" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_message_only(uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_automations'")" = 1 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
finish
