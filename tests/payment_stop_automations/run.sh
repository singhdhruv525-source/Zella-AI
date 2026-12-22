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
# grants), twice; applies again; drift refused both ways. The live switch controls (CodeAnt on #682): a business paused
# only by the payment stop can't be asked back to full service (ALREADY_ON) and can still be asked into message only, not
# counted; both controls archived, restored exactly, an archived copy changed (ROLLBACK_DRIFT) or missing
# (ROLLBACK_ARCHIVE_MISSING, also with zella_function_archive itself gone) refused, drift refused both ways. The apply
# checks an archive row already there (backend review of #682, P3): one that isn't the live version, or this file's
# version installed without its whole archived original, is refused VERSION_MISMATCH, changing nothing.
# The rollback's switch check (the race found in #682, as #679's): its row read FOR SHARE, so a direct update waits
# for the rollback, which gives up after 2 seconds changing nothing; a request that expires while the rollback waits
# for its locks no longer blocks it (tests/lib/lock_proof.sh).
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zr12_payauto_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_payauto_tpl_$$_$RANDOM}
# The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's
# (#740): a database that already exists is refused, a name another run holds is refused (tests/lib/build_live.sh
# refuses any other build of a claimed name), and only what this run made is dropped, by its OID, in the library's
# rename-then-drop step; a lost claim session, a failed drop or a failed fingerprint fails the run (CodeAnt on #679:
# no harness keeps its own drop)
. "$REPO/tests/lib/own_state.sh" zella_payment_stop_automations   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { zclaim_fail "the template's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_payment_stop_automations.sql"; RB="$REPO/sql/rollback/zella_payment_stop_automations_rollback.sql"
# BEFORE=1 (rebuild on production's state, 20 Dec 2026): run the same checks with a file that changes nothing, to show
# they fail without sql/zella_payment_stop_automations.sql
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
. "$REPO/tests/lib/lock_proof.sh"
LS=176ea134ef1067b01619d89c5ff4decd
# CodeAnt on #682 (P2): the live switch controls ask the stored message only state, never the payment stop
CTL="'public.zella_live_switch_ask_stop(uuid,text,uuid,text)'::regprocedure, 'public.zella_live_switch_request_on(uuid,text,uuid,text)'::regprocedure"
ctl() { q "select string_agg(md5(pg_get_functiondef(f)), ',' order by f::text) from unnest(array[$CTL]) f"; }
ask_on() { srv "select public.zella_live_switch_request_on('${U}3', 'full_service', '$1', 'Test full service') is not null"; }
ask_off() { srv "select public.zella_live_switch_ask_stop('${U}1', 'full_service', '$1', 'Test message only') ->> 'status'"; }
ARC() { q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_automations'"; }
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
if ! zown_now; then
switch true
[ "$(only "$A")" = f ] && [ "$(sms "$A")" != message_only ] && ok "before: a stopped business's texts pass the message only check with the switch on (the gap)" || bad "before"
CTL0=$(ctl)
switch false
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mo)" = "$LS" ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mo)" != "$LS" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(mo)
CTL1=$(ctl)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] && [ "$CTL1" != "$CTL0" ] && [ "$(ARC)" = 3 ] \
  && ok "applies again; live switches' zella_message_only and the two switch controls archived once" || bad "twice: $(ARC) $CTL0 $CTL1"
fi
# off: a dry run
switch false
[ "$(only "$A")/$(sms "$A")" != "t/message_only" ] && [ "$(only "$A")" = f ] && [ "$(autos dry_run)" -ge 1 ] && ok "while off: nothing changes for the stopped business, counted as a dry run" || bad "off $(autos dry_run)"
[ "$(state "$MA" paused)" = false ] && ok "while off: its members see no pause" || bad "state off"
# on
switch true
[ "$(sms "$A")/$(email "$A")" = "message_only/message_only" ] && ok "while on: the stopped business's text and email are refused (message_only)" || bad "on $(sms "$A") $(email "$A")"
[ "$(autos stopped)" -ge 2 ] && ok "each check is counted as stopped" || bad "count stopped"
[ "$(sms "$B")" != message_only ] && [ "$(only "$B")" = f ] && ok "another business isn't affected" || bad "B"
[ "$(only "$C")" = t ] && [ "$(sms "$C")" = message_only ] && ok "a business in message only still is" || bad "C"
# CodeAnt nitpick on #682: zella_prepare_sms and zella_prepare_email are STABLE, and the server's database API runs a
# STABLE function in a read-only transaction; the check they ask must answer there too (enforced, never an error), and
# is counted only where the transaction can write
ro() { "${P[@]}" -c "set client_min_messages = warning" -c "begin transaction read only" -c "set local role service_role" -c "select public.$1('$2', null, 'test') ->> 'reason'" -c "commit" 2>&1 | sed -E 's/^ERROR: +//' | head -1; }
RO0=$(autos stopped)
[ "$(ro zella_prepare_sms "$A")/$(ro zella_prepare_email "$A")" = "message_only/message_only" ] && [ "$(ro zella_prepare_sms "$B")" != message_only ] \
  && [[ "$(ro zella_prepare_sms "$B")" != *read-only* ]] && [ "$(autos stopped)" = "$RO0" ] \
  && ok "in a read-only transaction (a STABLE caller through the database API) the stopped business's text and email are still refused, never an error; not counted there" \
  || bad "read only: $(ro zella_prepare_sms "$A") / $(ro zella_prepare_email "$A") / $(ro zella_prepare_sms "$B") / counted $RO0 -> $(autos stopped)"
# CodeAnt on #682 (P2): the switch controls ask the stored message only state. A business paused only by the payment
# stop is not in message only: asking to return it to full service is refused (ALREADY_ON: approving would change
# nothing and report it done, NN-11), and an admin can still ask to put it in message only, which then stays after
# payment. Neither is counted as an automation check
AU0=$(autos stopped)
[ "$(ask_on "$A")" = ALREADY_ON ] && ok "a business paused only by the payment stop: asking for full service is refused, ALREADY_ON (NN-11)" || bad "request on A: $(ask_on "$A")"
[ "$(ask_off "$A")" = open ] && ok "a business paused only by the payment stop: an admin can still ask to put it in message only" || bad "ask stop A: $(ask_off "$A")"
[ "$(autos stopped)" = "$AU0" ] && ok "the switch controls are not counted as automation checks" || bad "control counted: $AU0 $(autos stopped)"
[ "$(ask_off "$C")" = ALREADY_OFF ] && [ "$(ask_on "$C")" = t ] && ok "a business in message only: asking to stop again is ALREADY_OFF, asking for full service works" || bad "C controls: $(ask_off "$C") $(ask_on "$C")"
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
if zown_now; then finish; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"; fi   # production now: only what the file does is checked
# rollback
switch false
[[ "$("${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_rollback.sql" 2>&1)" == *ROLLBACK_IN_USE*zella_message_only* ]] && ok "R12a's rollback refuses while zella_message_only asks its check" || bad "R12a rb"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mo)" = "$M1" ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(mo); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(mo)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
# the race found in #682 (CodeAnt on #679, the same in every part's rollback): tests/lib/lock_proof.sh's two checks
fpa() { echo "$(mo)/$(ctl)/$(ARC)"; }
RQ=$(ps_expired_request "$RB" "zpa_$ZCLAIM_DB" fpa "$LS/$CTL0/0")
[ "$RQ" = ok ] && ok "a request that expires while the rollback waits for its locks no longer blocks it (clock_timestamp, not the transaction's start)" \
  || bad "expired while waiting: $RQ"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fpa)" = "$M1/$CTL1/3" ] || bad "(set up) apply again after the expired-request check: $(fpa)"
SR=$(ps_switch_row "$RB" "zpa_$ZCLAIM_DB" fpa "$M1/$CTL1/3")
[ "$SR" = ok ] && ok "while the rollback runs, an update of the switch's row waits for it (the row is read FOR SHARE); it gives up after 2 seconds, changing nothing" \
  || bad "switch row during the rollback: $SR"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mo)" = "$LS" ] && [ "$(q "select provolatile::text || has_function_privilege('authenticated', 'public.zella_message_only(uuid)', 'execute')::text from pg_proc where proname = 'zella_message_only'")" = sfalse ] \
  && [ "$(q "select to_regprocedure('public.zella_payment_stop_state(uuid)') is null")" = t ] && [ "$(ctl)" = "$CTL0" ] && [ "$(ARC)" = 0 ] \
  && ok "rollback restores live switches' version exactly (stable, server only) and the two switch controls exactly, and drops the state read" || bad "rb $(mo) $(ctl)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mo)" = "$LS" ] && ok "rollback twice" || bad "rb twice"
# backend review of #682 (P3): the apply checks an archive row already there, never "on conflict do nothing": a row that
# is not the live version it would archive (its text changed, stored md5 kept) is refused, changing nothing, so the
# rollback could never run a text the file didn't archive (as #267 and #291 do)
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   select 'zella_payment_stop_automations', 'public.zella_message_only(uuid)', replace(pg_get_functiondef('public.zella_message_only(uuid)'::regprocedure), 'AS \$function\$', 'AS \$function\$ '), '$LS'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(mo)" = "$LS" ] && [ "$(ctl)" = "$CTL0" ] && [ "$(ARC)" = 1 ] \
  && [ "$(q "select to_regprocedure('public.zella_payment_stop_state(uuid)') is null")" = t ] \
  && ok "apply refuses an archive row of zella_message_only that is not its live version, changing nothing" || bad "apply stray archive: $(mo) $(ARC)"
q "delete from public.zella_function_archive where migration = 'zella_payment_stop_automations'" > /dev/null
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   select 'zella_payment_stop_automations', 'public.zella_live_switch_ask_stop(uuid,text,uuid,text)', pg_get_functiondef('public.zella_live_switch_ask_stop(uuid,text,uuid,text)'::regprocedure), 'f00f00f00f00f00f00f00f00f00f00f0'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(mo)" = "$LS" ] && [ "$(ctl)" = "$CTL0" ] && [ "$(ARC)" = 1 ] \
  && ok "apply refuses an archive row of a switch control whose stored md5 is not its live version, changing nothing" || bad "apply stray control archive: $(ctl) $(ARC)"
q "delete from public.zella_function_archive where migration = 'zella_payment_stop_automations'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mo)" = "$M1" ] && ok "applies again" || bad "reapply"
# CodeAnt on #682 (P2): the archived zella_message_only missing while this file's version is installed: the rollback
# refuses, changing nothing (it never drops the state read and leaves R12d's message_only behind)
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_automations'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING*archived* ]] && [ "$(mo)" = "$M1" ] && [ "$(q "select to_regprocedure('public.zella_payment_stop_state(uuid)') is not null")" = t ] \
  && ok "rollback refuses ROLLBACK_ARCHIVE_MISSING when the archived zella_message_only is missing, changing nothing" || bad "rb archive missing: $(mo)"
# backend review of #682 (P3): a re-run of the file with its archived originals gone refuses too (the rollback could not
# put them back), changing nothing
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] && [ "$(ARC)" = 0 ] \
  && ok "apply again refuses while this file's version is installed and its archived original is missing, changing nothing" || bad "reapply archive missing: $(ARC)"
q "update public.zella_function_archive set migration = 'zella_payment_stop_automations' where migration = 'zpl2_hidden'" > /dev/null
# CodeAnt Major on #682 (9 Dec): an archive row of this migration that is not one of the three it made (another
# signature) is never deleted unchecked: the rollback refuses (ROLLBACK_DRIFT), changing nothing, the row kept
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   values ('zella_payment_stop_automations', 'public.zr682_other(uuid)', 'select 1', md5('select 1'))" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archive* ]] && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] && [ "$(ARC)" = 4 ] \
  && ok "rollback refuses an unexpected archive row of this migration (ROLLBACK_DRIFT), changing nothing and keeping the row" || bad "rb unexpected archive row: $(mo) $(ARC)"
q "delete from public.zella_function_archive where migration = 'zella_payment_stop_automations' and signature = 'public.zr682_other(uuid)'" > /dev/null
# the archive pair check: an archived switch control runs only when its stored md5 and the md5 of its definition are
# both the version this file was written for; a changed definition (its stored md5 kept), or one missing while this
# file's version is installed, is refused, changing nothing
q "update public.zella_function_archive set definition = replace(definition, 'begin', 'begin  ') where migration = 'zella_payment_stop_automations' and signature = 'public.zella_live_switch_request_on(uuid,text,uuid,text)'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] && [ "$(ARC)" = 3 ] \
  && ok "rollback refuses a changed archived switch control (stored md5 kept), changing nothing" || bad "rb archive changed: $(mo) $(ctl) $(ARC)"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] && [ "$(ARC)" = 3 ] \
  && ok "apply again refuses a changed archived switch control, changing nothing" || bad "reapply archive changed: $(ARC)"
q "update public.zella_function_archive set definition = replace(definition, 'begin  ', 'begin') where migration = 'zella_payment_stop_automations' and signature = 'public.zella_live_switch_request_on(uuid,text,uuid,text)'" > /dev/null
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_automations' and signature = 'public.zella_live_switch_ask_stop(uuid,text,uuid,text)'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING*archived* ]] && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] \
  && ok "rollback refuses ROLLBACK_ARCHIVE_MISSING for a missing archived switch control, changing nothing" || bad "rb control missing: $(mo) $(ctl)"
q "update public.zella_function_archive set migration = 'zella_payment_stop_automations' where migration = 'zpl2_hidden'" > /dev/null
# the archive table itself gone while this file's versions are installed: ROLLBACK_ARCHIVE_MISSING, changing nothing
q "alter table public.zella_function_archive rename to zella_function_archive_zph12" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] \
  && [ "$(q "select to_regprocedure('public.zella_payment_stop_state(uuid)') is not null")" = t ] \
  && ok "rollback refuses ROLLBACK_ARCHIVE_MISSING when zella_function_archive itself is missing, changing nothing" || bad "rb archive table missing: $(mo)"
q "alter table public.zella_function_archive_zph12 rename to zella_function_archive" > /dev/null
[ "$(ARC)" = 3 ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mo)" = "$M1" ] && [ "$(ctl)" = "$CTL1" ] && ok "with its archive whole again, apply again changes nothing" || bad "reapply whole: $(ARC)"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_live_switch_ask_stop(uuid,text,uuid,text)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(mo)" = "$M1" ] && [ "$(ARC)" = 3 ] && ok "rollback refuses a changed switch control, changing nothing" || bad "rb control drift: $(mo) $(ARC)"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed switch control" || bad "apply control drift"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_live_switch_ask_stop(uuid,text,uuid,text)'::regprocedure), 'begin  ', 'begin'); end \$\$" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_message_only(uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(ARC)" = 3 ] && [ "$(ctl)" = "$CTL1" ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
finish; ZCLAIM_STATUS=$?
zown_again || ZCLAIM_STATUS=1
exit "$ZCLAIM_STATUS"
