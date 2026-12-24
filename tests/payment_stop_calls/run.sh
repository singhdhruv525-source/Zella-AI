#!/usr/bin/env bash
# The failed payment stop, part R12c (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; owner decisions D-76,
# D-123, D-125, D-126 of 5 Dec 2026), sql/zella_payment_stop_calls.sql: while a business is stopped for a failed payment
# and payment_stop_live is on, its calls are forwarded to its own fallback number, or end politely with an urgent
# platform alert when it has none; while off, nothing changes for callers and each call is counted as a dry run.
# Checks: before (a stopped business's calls are answered, the gap); refuses repeatable read; applies, twice (two
# archived versions); while off: answered as before, counted, the gate says what it would do; while on: forwarded to
# the business's own number whatever usage_enforcement.calls says, recorded as forwarded_payment, no minutes reminder or
# allowance alert; no number, or a number that rings back into Zella Voice: closed politely, closed_payment, one urgent
# alert a day; another business untouched and its gate answer unchanged; paying ends it at once; R12a's rollback refuses
# while the gate asks its check; rollback restores production's two functions exactly, keeps the call history (the check
# NOT VALID), twice; applies again; drift refused both ways. With a call's insert held open on assistant_deliveries,
# the file and its rollback each give up with a lock timeout, changing nothing (AI-12); lock waits read pg_locks, no sleeps.
# The rollback runs only the two checked archived rows (a stray one is refused, never run), and a request to turn the
# switch on that expires while it waits for its locks no longer blocks it.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_payment_stop_calls zella_calls_at_same_time   # applied (sql/MANIFEST): the state before it, then production now
DB=${DB:-zr12_paycalls_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_paycalls_tpl_$$_$RANDOM}
# The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's
# (#740): a database that already exists is refused, a name another run holds is refused (tests/lib/build_live.sh
# refuses any other build of a claimed name), and only what this run made is dropped, by its OID, in the library's
# rename-then-drop step; a lost claim session, a failed drop or a failed fingerprint fails the run (CodeAnt on #679: this
# script no longer has its own drop)
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
# the base is production just before card 10 (sql/zella_calls_at_same_time.sql, applied since 8 Dec 2026, 03ee44c3 ->
# c53f11fc), the state the main checks were written for; the card 10 section below applies it and checks the file on
# production's own version (c53f11fc -> 86d2f66d) and its rollback back to c53f11fc
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
# a build --until an applied file makes no template, so there is none to record
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { zclaim_fail "the template's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_payment_stop_calls.sql"; RB="$REPO/sql/rollback/zella_payment_stop_calls_rollback.sql"
# Lock proofs (AI-12; CodeAnt on #679): a session with a run-unique application name holds its locks in an open
# transaction, fed through a FIFO so it stays open without any sleep; every wait reads pg_locks after
# pg_stat_clear_snapshot(), only for this run's own application names, for 20 seconds at most
LK_DIR=$(mktemp -d); LK_FD=""; LK_PID=""; LK_N=0; LK_FIFO=""
lk_begin() {   # application name, statements: run in a transaction that stays open until lk_end (its output in $LK_FIFO.out)
  LK_N=$((LK_N + 1)); LK_FIFO="$LK_DIR/$LK_N"
  mkfifo "$LK_FIFO" || { bad "lock proof: no FIFO for $1"; finish; exit 1; }
  PGAPPNAME=$1 "${P[@]}" -f "$LK_FIFO" > "$LK_FIFO.out" 2>&1 & LK_PID=$!
  exec {LK_FD}> "$LK_FIFO"
  ( printf 'begin;\n%s\n' "$2" >&"$LK_FD" ) 2> /dev/null; }
lk_end() {   # commit or rollback the open transaction; its session's exit status (a write to a session that already
  # ended goes to a subshell, never ending the run)
  local rc=0
  [ -n "$LK_FD" ] || return 0
  ( printf '%s;\n' "${1:-commit}" >&"$LK_FD" ) 2> /dev/null; exec {LK_FD}>&-; LK_FD=""
  wait "$LK_PID" 2> /dev/null || rc=$?; LK_PID=""; return $rc; }
lk_seen() {   # application name, a condition on pg_locks l: t once a session of that name has such a lock, else f
  local w="select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '$1' and ($2)"
  "${P[@]}" -c "do \$\$ declare t0 timestamptz := clock_timestamp(); begin
      loop perform pg_stat_clear_snapshot(); exit when exists ($w) or clock_timestamp() > t0 + interval '20 seconds'; end loop; end \$\$" \
    -c "select pg_stat_clear_snapshot()" -c "select exists ($w)" | tail -1; }
lk_kill() {   # this run's own sessions of the given application names
  q "select count(pg_terminate_backend(pid)) from pg_stat_activity where application_name in ($(printf "'%s'," "$@" | sed 's/,$//'))" > /dev/null; }
lk_try() {   # file: its output, run with a 20 second cap, then the seconds it took
  local t0=$SECONDS out; out=$(PGAPPNAME=$LK_RUN timeout 20 "${P[@]}" -f "$1" 2>&1); echo "$out"; echo "took $((SECONDS - t0))"; }
lk_quick() { [[ "$(tail -1 <<< "$1")" =~ ^took\ [0-4]$ ]]; }   # gave up within about 2 to 4 seconds (the files wait 2)
zclaim_on_exit() { lk_end rollback; rm -rf "$LK_DIR"; return 0; }
fp() { q "select md5(pg_get_functiondef('public.zella_call_gate(uuid)'::regprocedure)) || ',' || md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure))"; }
PROD="90a0a69e06ec14294b9eb83a4dd1da34,03ee44c36607ca56782820a30bffee82"
ARCH() { q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_calls'"; }
CK() { q "select pg_get_constraintdef(oid) || ' ' || convalidated from pg_constraint where conname = 'assistant_deliveries_outcome_check'"; }
ND() { q "select count(*) from public.assistant_deliveries"; }
gate() { q "select public.zella_call_gate('$1') ->> '$2'"; }
call() { srv "select public.zella_assistant_for_call('$1', null, '$2')::text"; }
js() { python3 -I -c "import json,sys; d=json.loads(sys.argv[1]); print(d.get(sys.argv[2]))" "$2" "$1"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
enforce() { q "insert into public.platform_settings (key, value) values ('usage_enforcement', '{\"calls\": $1, \"messages\": false}') on conflict (key) do update set value = excluded.value" > /dev/null; }
# since zella_fallback_number_required a live business can't clear its number or save one that loops back, so on production now
# such a one is written as a business has it that was live before the rule (past the triggers; the call path must still cope)
fallback() { q "$(zown_now && echo 'set session_replication_role = replica;') update public.ai_agent_configs c set escalation_rules = coalesce(c.escalation_rules, '{}'::jsonb) || jsonb_build_object('fallback_number', '$2') from public.ai_agents a where a.id = c.agent_id and a.business_id = '$1'" > /dev/null; }
calls() { q "select coalesce((select counts #>> '{$1,calls}' from public.payment_stop_events where business_id = '$A'), '0')"; }
for b in "$A" "$B"; do
  q "with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$b', 'Receptionist', true, 'receptionist') returning id)
     insert into public.ai_agent_configs (agent_id, business_id) select id, '$b' from a" > /dev/null || bad "agent $b"
done
fallback "$A" "+15125550999"; fallback "$B" "+15125550998"
q "insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'), ('$B', 'active', null)" > /dev/null || bad subscriptions
# Tenant review on #679 (P3): an unaffected business with a published assistant, D, whose calls are served. The test
# platform settings a ready assistant needs (test values, as tests/assistant/delivery_test.sql sets them), and D's
# assistant published through the CRM's own path (draft, check, publish) by its owner
D=ca000000-0000-0000-0000-0000000000e1; DO_U=ca000000-0000-0000-0000-0000000000e9
VOICE=" ('voice_tts_provider', '\"11labs\"'), ('voice_tts_voice_id', '\"testvoice01\"'),"; zown_now && VOICE=""   # today production's own Cartesia voice (D-335)
q "insert into public.platform_settings (key, value) values ('vapi_server_url', '\"https://example.test/functions/v1/voice-rules\"'), ('vapi_credential_id', '\"cred-test\"'),
     ('voice_llm_provider', '\"anthropic\"'), ('voice_llm_vapi_models', '[\"test-llm-model\"]'),$VOICE
     ('voice_llm_model', to_jsonb(coalesce((select (regexp_match(prosrc, 'v_vapi_models text\[\] := array\[''([^'']+)'''))[1] from pg_proc where oid = 'public.zella_assistant_config(uuid)'::regprocedure), 'test-llm-model')))
   on conflict (key) do update set value = excluded.value;
   insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone, is_active)
     values ('$D', 'Dogwood Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550106', 'America/Chicago', true);
   insert into public.business_hours (business_id, weekday, opens, closes) select '$D', d, '09:00', '17:00' from generate_series(0, 6) d;
   insert into public.business_phone_numbers (business_id, e164, label, status, vapi_phone_number_id) values ('$D', '+15125550206', 'Main', 'active', 'vapi-test-d');
   insert into auth.users (id, email, email_confirmed_at) values ('$DO_U', 'owner@dogwood.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$D', '$DO_U', 'owner', 'active');
   with a as (insert into public.ai_agents (business_id, name, is_default, agent_type, status) values ('$D', 'Receptionist', true, 'receptionist', 'active') returning id)
   insert into public.ai_agent_configs (agent_id, business_id, system_prompt, escalation_rules, knowledge_base, appointment_rules)
     select id, '$D', 'You are the receptionist of Dogwood Test Salon. Help callers book and take messages.', '{\"transfer_enabled\": false, \"fallback_number\": \"+15125550997\"}', '{}', '{}' from a;
   insert into public.subscriptions (business_id, status, past_due_since) values ('$D', 'active', null)" > /dev/null || bad "business D"
# the publish error itself is reported (CodeAnt on #679: this used to run `select 1` and report 1)
PUBERR=$(q "do \$\$ declare v uuid; errs jsonb; base jsonb; ag uuid := (select id from public.ai_agents where business_id = '$D'); begin
     perform set_config('request.jwt.claims', '{\"sub\":\"$DO_U\",\"role\":\"authenticated\",\"aal\":\"aal1\"}', true);
     set local role authenticated;
     select jsonb_build_object('system_prompt', c.system_prompt, 'escalation_rules', c.escalation_rules, 'knowledge_base', c.knowledge_base, 'appointment_rules', c.appointment_rules)
       into base from public.ai_agent_configs c where c.agent_id = ag;
     v := public.zella_save_agent_config_draft(ag, base);
     errs := public.zella_validate_agent_config(v);
     if jsonb_array_length(coalesce(errs, '[]')) > 0 then raise exception 'not valid: %', errs; end if;
     perform public.zella_publish_agent_config(v);
   end \$\$" 2>&1 > /dev/null) || bad "publish D's assistant: $(echo "$PUBERR" | grep -m1 ERROR || echo "$PUBERR")"
# D's answer without the version and the delivery's own call id: what a call gets
dans() { python3 -I -c "import json,sys; d=json.loads(sys.argv[1]); print(json.dumps({k: d.get(k) for k in ('ok', 'outcome', 'version_id', 'config_hash', 'assistant')}, sort_keys=True))" "$1"; }
enforce false
NOGATE="'action','enforced','would_forward','would_close','usage_status','usage_reason','reason','number'"
gb() { q "select (select jsonb_object_agg(k, v) from jsonb_each(public.zella_call_gate('$B')) x(k, v) where k in ($NOGATE))::text"; }
if ! zown_now; then
switch true
[ "$(gate "$A" action)" = answer ] && ok "before: with the switch on, a stopped business's calls are still answered (the gap)" || bad "before $(gate "$A" action)"
fi   # on production now the unaffected businesses' answers are taken while the switch is off, and must be the same while it is on
GB=$(gb); CKP=$(CK)   # the outcome check as production has it
BPRE=$(call +15125550202 call-b-0)   # production's answer for the unaffected business
DPRE=$(call +15125550206 call-d-0)   # production's answer for D, whose assistant is published (served)
switch false
if ! zown_now; then
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$PROD" ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$PROD" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_calls'")" = 2 ] && ok "applies again; production's two versions archived once" || bad "twice"

# Reviewer's P1 on #679 (16031281): the release rehearsal applies each pending file as one transaction
# (sql/rollback/validate.py --migration), so the outcome check's scan is a pending file of its own,
# sql/zella_payment_stop_calls_validate.sql, listed right after this one in docs/admin/deploy-order.txt. This file
# adds the check NOT VALID in its one transaction (ACCESS EXCLUSIVE, 2 seconds at most); the validate file scans it in
# its own (SHARE UPDATE EXCLUSIVE, which a call's insert never waits for), version-guarded, with an exact rollback
VF="$REPO/sql/zella_payment_stop_calls_validate.sql"; VRB="$REPO/sql/rollback/zella_payment_stop_calls_validate_rollback.sql"
VSHAPE=""
for x in "--migration $F" "--migration $VF" "--lock $F" "--lock $VF" "$RB" "$VRB" "--lock $RB" "--lock $VRB"; do
  # shellcheck disable=SC2086 # the mode and the file are two words on purpose
  python3 -I "$REPO/sql/rollback/validate.py" $x > /dev/null 2>&1 || VSHAPE="$VSHAPE [$x]"
done
[ -z "$VSHAPE" ] && ! grep -qi 'validate constraint' "$F" \
  && ok "each file and each rollback is one transaction, the lock first (validate.py); this file never scans the check" || bad "shape:$VSHAPE; validate in the main file: $(grep -ci 'validate constraint' "$F")"
# both are applied since 12 Dec 2026: the order they went in is sql/MANIFEST's (while pending it was docs/admin/deploy-order.d)
NEXT=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$' | grep -A1 -x 'zella_payment_stop_calls' | tail -1)
[ "$NEXT" = zella_payment_stop_calls_validate ] && ok "applied order: the validate file came right after this one (sql/MANIFEST)" || bad "applied order: after zella_payment_stop_calls comes '$NEXT'"
CKF=$(CK)
[[ "$CKF" == *" NOT VALID false" ]] && ok "after this file the check is added, NOT VALID (no scan under its lock)" || bad "after the file: $CKF"
CKVAL="${CKF% NOT VALID false} true"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$VF" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(CK)" = "$CKF" ] \
  && ok "the validate file refuses repeatable read, changing nothing" || bad "validate isolation: $(CK)"
# a call's insert held open: the scan doesn't wait for it, and it doesn't wait for the scan
LK_HOLD=zpc_vhold_$ZCLAIM_DB; LK_RUN=zpc_vrun_$ZCLAIM_DB; ND0=$(ND)
lk_begin "$LK_HOLD" "insert into public.assistant_deliveries (business_id, provider_call_id, outcome) values ('$B', 'call-validate-held', 'served');"
[ "$(lk_seen "$LK_HOLD" "l.relation = 'public.assistant_deliveries'::regclass and l.mode = 'RowExclusiveLock' and l.granted")" = t ] || bad "(set up) the held insert's lock"
OUTV=$(lk_try "$VF"); lk_end rollback
! grep -q ERROR <<< "$OUTV" && lk_quick "$OUTV" && [ "$(CK)" = "$CKVAL" ] && [ "$(ND)" = "$ND0" ] \
  && ok "the validate file scans the check while a call's insert is held open, without waiting; the check ends validated" || bad "validate with a call held: $(grep -m1 ERROR <<< "$OUTV"); $(tail -1 <<< "$OUTV"); $(CK)"
"${P[@]}" -f "$VF" > /dev/null 2>&1 && [ "$(CK)" = "$CKVAL" ] && [ "$(fp)" = "$M1" ] && ok "the validate file runs again, changing nothing" || bad "validate twice: $(CK)"
# the validate file's rollback drops and adds the check (ACCESS EXCLUSIVE): with a call's insert held open it gives up
# with a lock timeout within about 2 seconds, changing nothing (the reviewer's P3 on e432fb5a; AI-12)
lk_begin "$LK_HOLD" "insert into public.assistant_deliveries (business_id, provider_call_id, outcome) values ('$B', 'call-validate-rb-held', 'served');"
[ "$(lk_seen "$LK_HOLD" "l.relation = 'public.assistant_deliveries'::regclass and l.mode = 'RowExclusiveLock' and l.granted")" = t ] || bad "(set up) the held insert's lock, before the validate rollback"
OUTVR=$(lk_try "$VRB"); lk_end rollback
grep -q 'lock timeout' <<< "$OUTVR" && lk_quick "$OUTVR" && [ "$(CK)" = "$CKVAL" ] && [ "$(ND)" = "$ND0" ] \
  && ok "with a call's insert held open the validate rollback gives up (lock timeout) within seconds, changing nothing" || bad "validate rollback with a call held: $(grep -m1 ERROR <<< "$OUTVR"); $(tail -1 <<< "$OUTVR"); $(CK)"
"${P[@]}" -f "$VRB" > /dev/null 2>&1 && [ "$(CK)" = "$CKF" ] && "${P[@]}" -f "$VRB" > /dev/null 2>&1 && [ "$(CK)" = "$CKF" ] && [ "$(fp)" = "$M1" ] \
  && ok "its rollback puts the check back NOT VALID exactly, twice, nothing else changed" || bad "validate rollback: $(CK)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(CK)" = "$CKP" ] || bad "(set up) the main rollback before the validate file's guards: $(CK)"
[[ "$("${P[@]}" -f "$VF" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(CK)" = "$CKP" ] && [[ "$("${P[@]}" -f "$VRB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(CK)" = "$CKP" ] \
  && ok "without this file's check the validate file refuses (VERSION_MISMATCH) and its rollback refuses (ROLLBACK_DRIFT), changing nothing" || bad "validate guards: $(CK)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)|$(CK)|$(ARCH)" = "$M1|$CKF|2" ] || bad "(set up) the file applied again after the validate checks: $(fp) $(CK)"
# AI-12 (CodeAnt on #679): every call inserts into assistant_deliveries, and the file's and the rollback's change of its
# check take ACCESS EXCLUSIVE on it. With a call's insert held open, each gives up with a lock timeout within 4 seconds
# (never queued, holding up every later call behind it), changing nothing
LK_HOLD=zpc_hold_$ZCLAIM_DB; LK_RUN=zpc_ddl_$ZCLAIM_DB; CK0=$(CK); ND0=$(ND)
lk_begin "$LK_HOLD" "insert into public.assistant_deliveries (business_id, provider_call_id, outcome) values ('$B', 'call-lock-held', 'served');"
HELD=$(lk_seen "$LK_HOLD" "l.granted and l.relation = 'public.assistant_deliveries'::regclass and l.mode = 'RowExclusiveLock'")
OUTR=$(lk_try "$RB"); OUTA=$(lk_try "$F")
lk_end rollback; lk_kill "$LK_HOLD" "$LK_RUN"
[ "$HELD" = t ] && [[ "$OUTR" == *"lock timeout"* ]] && [[ "$OUTA" == *"lock timeout"* ]] && lk_quick "$OUTR" && lk_quick "$OUTA" \
  && [ "$(fp)|$(CK)|$(ND)|$(ARCH)" = "$M1|$CK0|$ND0|2" ] \
  && ok "with a call's insert held open on assistant_deliveries, the rollback and the file each give up with a lock timeout within 4 seconds, changing nothing (AI-12)" \
  || bad "lock wait: held $HELD; rollback: $(grep -m1 -E 'ERROR' <<< "$OUTR") $(tail -1 <<< "$OUTR"); file: $(grep -m1 -E 'ERROR' <<< "$OUTA") $(tail -1 <<< "$OUTA"); $(fp) $(CK) $(ND) $(ARCH)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$PROD" ] && [ "$(CK)" = "$CKP" ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)|$(CK)|$(ARCH)" = "$M1|$CK0|2" ] \
  && ok "once the call ends, the rollback runs (the check back, validated: no call has a new outcome yet) and the file applies again" || bad "after the lock check: $(fp) $(CK) $(ARCH)"

fi
# off: a dry run (D-125)
R=$(call +15125550201 call-off-1)
[[ "$(js outcome "$R")" != forward && "$(js outcome "$R")" != closed ]] && [ "$(calls dry_run)" = 1 ] && ok "while off: the call is handled as before ($(js outcome "$R")), counted as a dry run" || bad "off: $R"
[ "$(gate "$A" action)/$(gate "$A" payment_stopped)/$(gate "$A" payment_enforced)/$(gate "$A" payment_would)" = "answer/true/false/forward" ] && ok "while off: the gate says it would forward" || bad "off gate"

# on: forwarded to its own number (D-76), whatever usage_enforcement.calls says
switch true
[ "$(gate "$A" action)/$(gate "$A" reason)/$(gate "$A" number)" = "forward/payment_stopped/+15125550999" ] && ok "while on: the gate forwards to the business's own number" || bad "on gate $(gate "$A" action)"
R=$(call +15125550201 call-on-1)
[ "$(js outcome "$R")/$(js reason "$R")/$(js forward_number "$R")" = "forward/payment_stopped/+15125550999" ] && ok "the call is forwarded to the business's own number (D-76)" || bad "on call: $R"
[ "$(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-on-1'")" = forwarded_payment ] && [ "$(calls stopped)" = 1 ] && ok "recorded as forwarded_payment and counted as stopped" || bad "delivery"
[ "$(q "select count(*) from public.platform_alerts where business_id = '$A' and kind in ('usage_allowance_unknown', 'payment_stop_no_number')")/$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'minutes_used_up'")" = "0/0" ] \
  && ok "no minutes reminder and no allowance alert (they would be untrue)" || bad "untrue notices"
enforce true
[ "$(js outcome "$(call +15125550201 call-on-2)")" = forward ] && ok "the same with usage enforcement on" || bad "enforce on"
enforce false
# CodeAnt nitpick on #679: the unaffected business's call gets exactly the answer production gave it before the file
# (the gate's answer; with the test voice settings its assistant is ready, though it has no published version, so it is
# served), recorded the same way; not only "not forwarded", so a call closed by mistake fails here too
R=$(call +15125550202 call-b-1)
[ "$(gb)" = "$GB" ] && [ "$(gate "$B" payment_stopped)/$(gate "$B" payment_enforced)/$(gate "$B" action)" = "false/false/answer" ] \
  && [ "$(js ok "$BPRE")/$(js outcome "$BPRE")" = "True/served" ] && [ "$R" = "$BPRE" ] \
  && [ "$(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-b-1'")" = served ] \
  && ok "another business: its call gets exactly production's answer (served, recorded as such), its gate answer unchanged" || bad "B $(gb) vs $GB; before $(js outcome "$BPRE"); now $(js outcome "$R"); same answer: $([ "$R" = "$BPRE" ] && echo yes || echo no)"
# Tenant review on #679 (P3): a business with a published assistant is served exactly as before the file (the same
# version, assistant and config hash), recorded as served, its gate answering; neither unaffected business has a payment
# stop record or any platform alert
R=$(call +15125550206 call-d-1)
[ "$(js ok "$DPRE")/$(js outcome "$DPRE")" = "True/served" ] && [ "$(dans "$R")" = "$(dans "$DPRE")" ] \
  && [ "$(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-d-1'")" = served ] \
  && [ "$(gate "$D" payment_stopped)/$(gate "$D" payment_enforced)/$(gate "$D" action)" = "false/false/answer" ] \
  && ok "a business with a published assistant: served exactly as before the file (same version, assistant and config hash)" \
  || bad "D before $(js outcome "$DPRE") $(js version_id "$DPRE"); now $(js outcome "$R") $(js version_id "$R"); same answer: $([ "$(dans "$R")" = "$(dans "$DPRE")" ] && echo yes || echo no)"
[ "$(q "select count(*) from public.payment_stop_events where business_id in ('$B', '$D')")/$(q "select count(*) from public.platform_alerts where business_id in ('$B', '$D')")" = "0/0" ] \
  && ok "the unaffected businesses have no payment stop record and no platform alert" \
  || bad "unaffected: events $(q "select count(*) from public.payment_stop_events where business_id in ('$B', '$D')"), alerts $(q "select string_agg(kind, ',') from public.platform_alerts where business_id in ('$B', '$D')")"

# no number to forward to (D-126): the polite end, one urgent alert a day
fallback "$A" ""
# CodeAnt on #679: one payment-stop answer for the record and the routing: while a call is being decided, the
# business's subscription and the stop switch can't change under it (held to the end of that call's transaction). The
# call's transaction stays open (lk_begin); it holds both rows FOR SHARE (ROW SHARE on each table, read from pg_locks);
# an update of each then waits for it (an ungranted lock in pg_locks) and goes through once the call commits
CALL_APP=zpc_call_$ZCLAIM_DB; SW_APP=zpc_sw_$ZCLAIM_DB; SUB_APP=zpc_sub_$ZCLAIM_DB
lk_begin "$CALL_APP" "set role service_role; select public.zella_assistant_for_call('+15125550201', null, 'call-held-1') is not null;"
CHS=$(lk_seen "$CALL_APP" "l.granted and l.mode = 'RowShareLock' and l.relation = 'public.subscriptions'::regclass")
CHP=$(lk_seen "$CALL_APP" "l.granted and l.mode = 'RowShareLock' and l.relation = 'public.platform_settings'::regclass")
PGAPPNAME=$SW_APP "${P[@]}" -c "update public.platform_settings set value = value where key = 'payment_stop_live'" > /dev/null 2>&1 & SWP=$!
PGAPPNAME=$SUB_APP "${P[@]}" -c "update public.subscriptions set past_due_since = past_due_since where business_id = '$A'" > /dev/null 2>&1 & SUBP=$!
SWW=$(lk_seen "$SW_APP" "not l.granted"); SUBW=$(lk_seen "$SUB_APP" "not l.granted")
CALLRC=0; lk_end commit || CALLRC=$?
SWRC=0; wait "$SWP" || SWRC=$?; SUBRC=0; wait "$SUBP" || SUBRC=$?
[ "$CHS/$CHP/$SUBW/$SWW/$CALLRC/$SUBRC/$SWRC" = "t/t/t/t/0/0/0" ] && [ "$(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-held-1'")" = closed_payment ] \
  && ok "while a call is decided, its business's subscription and the stop switch wait for it, then change once it ends (one answer for record and route)" \
  || bad "held: call holds subscriptions $CHS, platform_settings $CHP; subscription waited $SUBW, switch waited $SWW; exits $CALLRC/$SUBRC/$SWRC; $(cat "$LK_FIFO.out")"
R=$(call +15125550201 call-nonum-1)
[ "$(js outcome "$R")/$(js reason "$R")" = "closed/payment_stopped" ] && [ "$(gate "$A" reason)" = no_number_to_forward_to ] && ok "no number: the call ends politely (closed)" || bad "no number: $R"
[ "$(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-nonum-1'")" = closed_payment ] && ok "recorded as closed_payment" || bad "closed delivery"
call +15125550201 call-nonum-2 > /dev/null
[ "$(q "select count(*) || '/' || min(severity) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'")" = "1/urgent" ] && ok "Zella Voice gets one urgent alert, not one per call" || bad "alert $(q "select count(*) from public.platform_alerts where kind = 'payment_stop_no_number'")"
# CodeAnt nitpicks on #679: the alert says "paused for payment", the established wording (web/src/connectionState.js,
# docs/ZELLA_STATUS_LANGUAGE_GUIDE.md), in the alert and in the admin catalog's label for its kind, which match
NNT="Calls ended: paused for payment, no number to forward to"
NNC=$(python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))['alert_kinds']['payment_stop_no_number'])" "$REPO/web/supabase/functions/_shared/catalog.json")
[ "$(q "select title from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'")" = "$NNT" ] && [ "$NNC" = "$NNT" ] \
  && [ "$(q "select count(*) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number' and detail like '%is paused for a failed payment%' and detail not like '%stopped%'")" = 1 ] \
  && ok "the alert and its catalog label say paused for payment" || bad "alert wording: $(q "select title || ' | ' || detail from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'"); catalog: $NNC"
# CodeAnt on #679: once a day per business, also after the first alert was resolved the same day
q "select public.zella_resolve_platform_alerts('payment_stop_no_number', '$A', null, 'seen')" > /dev/null
N3=$(call +15125550201 call-nonum-3)   # its answer is checked too (CodeAnt round 5 on #679): still closed, no number
[ "$(js outcome "$N3")" = closed ] && [ "$(q "select count(*) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'")/$(q "select count(*) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number' and status <> 'resolved'")" = "1/0" ] \
  && ok "after the alert is resolved, more calls that day raise no second alert (once a day per business)" || bad "resolved then again: $(q "select count(*) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'")"
fallback "$A" "+15125550201"
[ "$(js outcome "$(call +15125550201 call-loop-1)")" = closed ] && ok "a number that rings back into Zella Voice is never forwarded to" || bad "loop"
fallback "$A" "+15125550999"

# paying ends it at once
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
R=$(call +15125550201 call-paid-1); [[ "$(js outcome "$R")" != forward && "$(js outcome "$R")" != closed ]] && [ "$(gate "$A" payment_stopped)" = false ] && ok "paid: answered again at once" || bad "paid: $R"

if zown_now; then finish; exit "$?"; fi
# rollback
switch false
[[ "$("${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_rollback.sql" 2>&1)" == *ROLLBACK_IN_USE*zella_call_gate* ]] && ok "R12a's rollback refuses while the gate asks its check" || bad "R12a rb"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$M1" ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fp); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fp)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
# CodeAnt on #679: a request to turn the switch on that expires while the rollback waits for its locks no longer
# blocks it. The rollback's transaction starts, then waits for the schema change lock (held here, seen in pg_locks); a
# request is made that expires a second later, after that start; once it has expired the lock is released. Judged by
# now() (the transaction's start) it would still be waiting; by clock_timestamp() it has expired, so the rollback runs
RQ_HOLD=zpc_rqhold_$ZCLAIM_DB; RQ_RUN=zpc_rqrun_$ZCLAIM_DB
lk_begin "$RQ_HOLD" "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));"
RQH=$(lk_seen "$RQ_HOLD" "l.granted and l.locktype = 'advisory'")
PGAPPNAME=$RQ_RUN "${P[@]}" -f "$RB" > "$LK_DIR/rq.out" 2>&1 & RQP=$!
RQW=$(lk_seen "$RQ_RUN" "not l.granted and l.locktype = 'advisory'")
q "insert into public.live_switch_requests (switch_key, reason, requested_by, expires_at)
   values ('payment_stop_live', 'f8 expiring request', '${U}1', clock_timestamp() + interval '1 second')" > /dev/null || bad "request"
q "do \$\$ begin loop exit when clock_timestamp() > (select expires_at from public.live_switch_requests where reason = 'f8 expiring request'); end loop; end \$\$" > /dev/null
lk_end commit; RQRC=0; wait "$RQP" || RQRC=$?
[ "$RQH/$RQW/$RQRC" = "t/t/0" ] && [ "$(fp)" = "$PROD" ] \
  && ok "a request that expires while the rollback waits for its locks no longer blocks it (clock_timestamp, not the transaction's start)" \
  || bad "expired while waiting: held $RQH, waited $RQW, exit $RQRC, $(grep -m1 ERROR "$LK_DIR/rq.out") $(fp)"
q "update public.live_switch_requests set status = 'expired' where reason = 'f8 expiring request'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] || bad "(set up) apply again after the expired-request check"
# CodeAnt round 5 on #679 (disputed with this test): a switch-on request takes the switch's lock first
# (zella_live_switch_request_on starts with zella_live_switch_lock('payment_stop_live', null), the lock the rollback
# holds to its commit), so one that arrives while the rollback runs waits for it, then runs after the commit and sees
# the rolled back state; it can never insert between the rollback's check and its commit. Here a second session holds
# the switch's row FOR UPDATE, so the rollback, already holding the switch's lock, waits on the row (FOR SHARE); a
# third session then starts a request the way request_on does (the switch's lock, then the requests table, then its
# row) and is seen waiting on the advisory lock; the row is released; the rollback commits, then the request, which
# reads production's zella_call_gate inside its own transaction
RC_ROW=zpc_rcrow_$ZCLAIM_DB; RC_RB=zpc_rcrb_$ZCLAIM_DB; RC_RQ=zpc_rcrq_$ZCLAIM_DB
lk_begin "$RC_ROW" "select 1 from public.platform_settings where key = 'payment_stop_live' for update;"
RCH=$(lk_seen "$RC_ROW" "l.granted and l.locktype = 'transactionid'")
PGAPPNAME=$RC_RB "${P[@]}" -f "$RB" > "$LK_DIR/rc_rb.out" 2>&1 & RCB=$!
RCW=$(lk_seen "$RC_RB" "not l.granted and l.locktype in ('tuple', 'transactionid')")
# the request is zella_live_switch_request_on itself (the reviewer's P3 on 152aef6e: end to end, not its steps
# replayed), by the fixture's Zella Voice owner, as the server calls it
PGAPPNAME=$RC_RQ "${P[@]}" -c "begin" -c "set local role service_role" \
  -c "select 'req:' || public.zella_live_switch_request_on('${U}1', 'payment_stop_live', null, 'f8 request during rollback')" \
  -c "select 'saw:' || md5(pg_get_functiondef('public.zella_call_gate(uuid)'::regprocedure))" -c "commit" > "$LK_DIR/rc_rq.out" 2>&1 & RCQ=$!
RCQW=$(lk_seen "$RC_RQ" "not l.granted and l.locktype = 'advisory'")
lk_end commit; RCBRC=0; wait "$RCB" || RCBRC=$?; RCQRC=0; wait "$RCQ" || RCQRC=$?
RCSAW=$(sed -n 's/^saw://p' "$LK_DIR/rc_rq.out"); RCREQ=$(sed -n 's/^req://p' "$LK_DIR/rc_rq.out")
[ "$RCH/$RCW/$RCQW/$RCBRC/$RCQRC" = "t/t/t/0/0" ] && [ "$(fp)" = "$PROD" ] && [ "$RCSAW" = "${PROD%%,*}" ] \
  && [ -n "$RCREQ" ] && [ "$(q "select status || '/' || requested_by from public.live_switch_requests where id = '$RCREQ'")" = "requested/${U}1" ] \
  && ok "a switch-on request that arrives during the rollback waits for its commit, then sees the rolled back functions" \
  || bad "request during rollback: row $RCH, rollback waited $RCW, request waited $RCQW, exits $RCBRC/$RCQRC, saw $RCSAW, $(grep -m1 ERROR "$LK_DIR/rc_rb.out") $(grep -m1 ERROR "$LK_DIR/rc_rq.out") $(fp)"
q "update public.live_switch_requests set status = 'expired' where reason = 'f8 request during rollback'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] || bad "(set up) apply again after the request-during-rollback check"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$PROD" ] && ok "rollback restores production's two functions exactly" || bad "rb $(fp)"
[ "$(q "select convalidated from pg_constraint where conname = 'assistant_deliveries_outcome_check'")" = f ] && [ "$(q "select count(*) from public.assistant_deliveries where outcome like '%_payment'")" -ge 3 ] \
  && ok "the call history is kept (the outcome check is back, not valid for those rows)" || bad "rb check"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$PROD" ] && ok "rollback twice" || bad "rb twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && ok "applies again after the rollback" || bad "reapply"
# CodeAnt on #679 (security): only the two checked archived rows are run. A stray row archived under this migration
# (here one whose text would create a table) is refused before anything is restored or deleted, never executed
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   values ('zella_payment_stop_calls', 'public.zpc_stray()', 'create table public.zpc_stray_ran (x integer)', md5('create table public.zpc_stray_ran (x integer)'))" > /dev/null || bad "stray row"
STR=$("${P[@]}" -f "$RB" 2>&1)
[[ "$STR" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$M1" ] && [ -z "$(q "select to_regclass('public.zpc_stray_ran')")" ] && [ "$(ARCH)" = 3 ] \
  && ok "rollback refuses a stray archived row for its migration, never running it, changing nothing" \
  || bad "stray archived row: $(grep -m1 ERROR <<< "$STR") $(fp) ran=$(q "select to_regclass('public.zpc_stray_ran')") archived=$(ARCH)"
q "drop table if exists public.zpc_stray_ran" > /dev/null
q "delete from public.zella_function_archive where migration = 'zella_payment_stop_calls' and signature = 'public.zpc_stray()'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && [ "$(ARCH)" = 2 ] || bad "(set up) back to the applied file after the stray row check: $(fp) $(ARCH)"
# CodeAnt nitpick on #679: the rollback reads the switch's row FOR SHARE, so a direct UPDATE that would turn the stop on
# after its check waits for the rollback to end. The rollback is held inside its 2 second wait (another session holds
# zella_function_archive), past its switch check; an UPDATE of the switch's row (to the same value) is then seen waiting
# on that row in pg_locks, until the rollback stops on its lock timeout, changing nothing. Synced on pg_locks, never on
# sleeps
SR_HOLD=zpc_srhold_$ZCLAIM_DB; SR_RUN=zpc_srrun_$ZCLAIM_DB; SR_UPD=zpc_srupd_$ZCLAIM_DB
lk_begin "$SR_HOLD" "lock table public.zella_function_archive in access exclusive mode;"
SRH=$(lk_seen "$SR_HOLD" "l.granted and l.relation = 'public.zella_function_archive'::regclass and l.mode = 'AccessExclusiveLock'")
PGAPPNAME=$SR_RUN "${P[@]}" -f "$RB" > "$LK_DIR/sr.out" 2>&1 & SRP=$!
SRW=$(lk_seen "$SR_RUN" "not l.granted and l.relation = 'public.zella_function_archive'::regclass")
PGAPPNAME=$SR_UPD timeout 20 "${P[@]}" -c "update public.platform_settings set value = value where key = 'payment_stop_live'" > "$LK_DIR/su.out" 2>&1 & SUP=$!
SRU=$(lk_seen "$SR_UPD" "not l.granted and l.locktype = 'transactionid'")
# the holder stays until the rollback stops on its 2 second lock timeout (nothing changed); only then is it released
SRRC=0; wait "$SRP" 2> /dev/null || SRRC=$?; lk_end rollback; wait "$SUP" 2> /dev/null
[ "$SRH/$SRW/$SRU" = "t/t/t" ] && [ "$SRRC" != 0 ] && grep -q 'lock timeout' "$LK_DIR/sr.out" && [ "$(fp)" = "$M1" ] \
  && ok "while the rollback runs, an update of the switch's row waits for it (the row is read FOR SHARE)" \
  || bad "switch row during the rollback: held $SRH, rollback waited $SRW, update waited $SRU, exit $SRRC, $(grep -m1 ERROR "$LK_DIR/sr.out") $(fp)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] || bad "(set up) the file applied after the switch row check: $(fp)"
# 8 Dec 2026: production's zella_assistant_for_call is card 10's (sql/zella_calls_at_same_time.sql applied, c53f11fc:
# calls at the same time from the plan, D-105). The file accepts it and makes card 10's exact change in its own version
# (86d2f66d), so the plan-based limit is kept; the rollback gives back c53f11fc, never 03ee44c3
P10="90a0a69e06ec14294b9eb83a4dd1da34,c53f11fc73208b85bde7d9bc35ae0b87"; M10="91549aa5a536820f8bc3cd4e1090551a,86d2f66d46f0626718765e594c87ff5c"
AFD="select pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && e=$("${P[@]}" -f "$REPO/sql/zella_calls_at_same_time.sql" 2>&1 | grep -m1 ERROR)
[ "$(fp)" = "$P10" ] && ok "(set up) card 10 on production's version: c53f11fc" || bad "card 10 set up: $(fp) $e"
"${P[@]}" -f "$F" > /dev/null 2>&1; e=$("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)
[ "$(fp)" = "$M10" ] && [ "$(q "$AFD" | grep -c 'zella_concurrent_call_limit(v_biz)')" = 1 ] && [ "$(q "$AFD" | grep -c 'voice_max_concurrent_calls')" = 0 ] \
  && [ "$(q "$AFD" | grep -c 'zella_payment_stop_note')" -ge 1 ] && [ "$(q "select definition_md5 from public.zella_function_archive where migration = 'zella_payment_stop_calls' and signature = 'public.zella_assistant_for_call(text,text,text)'")" = c53f11fc73208b85bde7d9bc35ae0b87 ] \
  && ok "applies on card 10's version, twice: 86d2f66d, the limit from the plan kept, the payment stop added, c53f11fc archived" \
  || bad "apply on card 10: $(fp) $e"
# the archived original must be the one this version replaced: 03ee44c3 (production's before card 10, whole) put in its
# place is refused, changing nothing
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   select 'zpc_c53_saved', signature, definition, definition_md5 from public.zella_function_archive
    where migration = 'zella_payment_stop_calls' and signature = 'public.zella_assistant_for_call(text,text,text)'" > /dev/null
q "update public.zella_function_archive t set definition = o.definition, definition_md5 = o.definition_md5 from public.zella_function_archive o
    where t.migration = 'zella_payment_stop_calls' and t.signature = 'public.zella_assistant_for_call(text,text,text)'
      and o.migration = 'zella_calls_at_same_time' and o.signature = t.signature and o.definition_md5 = '03ee44c36607ca56782820a30bffee82'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$M10" ] && ok "rollback refuses 03ee44c3 as the original of 86d2f66d, changing nothing" || bad "mispaired archive: $(fp)"
q "update public.zella_function_archive t set definition = o.definition, definition_md5 = o.definition_md5 from public.zella_function_archive o
    where t.migration = 'zella_payment_stop_calls' and t.signature = 'public.zella_assistant_for_call(text,text,text)'
      and o.migration = 'zpc_c53_saved' and o.signature = t.signature; delete from public.zella_function_archive where migration = 'zpc_c53_saved'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$P10" ] && [ "$(ARCH)" = 0 ] && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$P10" ] \
  && ok "rollback on card 10's version gives back c53f11fc exactly, twice" || bad "rb on card 10: $(fp) $(ARCH)"
"${P[@]}" -f "$REPO/sql/rollback/zella_calls_at_same_time_rollback.sql" > /dev/null 2>&1 && [ "$(fp)" = "$PROD" ] \
  && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] || bad "(set up) back to production's version before card 10 and the file: $(fp)"
# an archived text runs only when it is the paired original, whole: its stored md5 and the md5 of its definition both
# production's. A changed archived definition, or a changed stored md5, is refused before anything is restored or
# deleted (ROLLBACK_DRIFT), changing nothing
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_payment_stop_calls' and signature = 'public.zella_assistant_for_call(text,text,text)'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(fp)" = "$M1" ] && [ "$(ARCH)" = 2 ] \
  && ok "rollback refuses an archived definition that is not production's, whole, changing nothing" || bad "rb changed archived definition: $(fp)"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_payment_stop_calls' and signature = 'public.zella_assistant_for_call(text,text,text)'" > /dev/null
q "update public.zella_function_archive set definition_md5 = md5('another') where migration = 'zella_payment_stop_calls' and signature = 'public.zella_call_gate(uuid)'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(fp)" = "$M1" ] && [ "$(ARCH)" = 2 ] \
  && ok "rollback refuses an archived copy whose stored md5 is not production's, changing nothing" || bad "rb changed archived md5: $(fp)"
q "update public.zella_function_archive set definition_md5 = md5(definition) where migration = 'zella_payment_stop_calls' and signature = 'public.zella_call_gate(uuid)'" > /dev/null
# the archived functions missing while this file's are installed: the rollback refuses, changing nothing (it never
# returns quietly with R12c's gate still in place; the pattern CodeAnt found in R12d's rollback on #682)
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_calls'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(fp)" = "$M1" ] && ok "rollback refuses when the archived functions are missing (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "rb archive missing: $(fp)"
q "update public.zella_function_archive set migration = 'zella_payment_stop_calls' where migration = 'zpl2_hidden'" > /dev/null
# CodeAnt on #679 (P2): one archived copy missing while that function has drifted: the rollback refuses before it
# restores the other function or deletes anything
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_calls' and signature = 'public.zella_call_gate(uuid)'" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_call_gate(uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
AFC=$(q "select md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure))")
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(q "select md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure))")" = "$AFC" ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_calls'")" = 1 ] \
  && ok "rollback refuses when one archived copy is missing and that function drifted, changing nothing" || bad "rb one archive missing, drifted"
q "update public.zella_function_archive set migration = 'zella_payment_stop_calls' where migration = 'zpl2_hidden'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed gate" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_calls'")" = 2 ] && ok "rollback refuses a changed gate, changing nothing" || bad "drift rb"
finish; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
