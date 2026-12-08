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
# NOT VALID), twice; applies again; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zr12_paycalls_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_paycalls_tpl_$$_$RANDOM}
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh (not
# merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database and template
# names claimed with a session advisory lock whether or not they exist; a failed lookup refuses; the OIDs recorded
# after every build, a failed one included; only what this run made is dropped, by its OID; a failed drop or fingerprint
# fails the run. ZELLA_NAME_CLAIMED and ZELLA_NAME_CLAIM_PID are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null   # made by zclaim_init
# the claims a session (pid) holds among the given quoted names: one row per name held, as tests/lib/build_live.sh checks
zclaim_held_sql() { local pid=$1; shift; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid"; }
zclaim_psql() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres "$@"; }
zclaim_fail() { [ -z "$ZCLAIM_FAILS" ] || echo "$*" >> "$ZCLAIM_FAILS"; echo "FAIL $*"; }
zclaim_oid() { zclaim_psql -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
zclaim_ask() {   # one statement on the claim session; prints its one-line answer, or fails when the session didn't answer
  local got=""
  { echo "$1" >&"${ZCLAIM_LK[1]}"; } 2> /dev/null || return 1
  read -r -t 10 got <&"${ZCLAIM_LK[0]}" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
  [ "$(zclaim_ask "select count(*) from ($(zclaim_held_sql "pg_backend_pid()" "'$ZCLAIM_DB'" "'$ZCLAIM_TPL'")) h;")" = 2 ]
}
zclaim_check() {
  zclaim_alive && return 0
  unset ZELLA_NAME_CLAIMED ZELLA_NAME_CLAIM_PID
  zclaim_fail "the session holding this run's name claims has ended; nothing more is built (another run may now own $ZCLAIM_DB)"
  exit 1; }
zclaim_init() {   # database, template
  ZCLAIM_DB=$1; ZCLAIM_TPL=$2
  local n o
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: database name '$n' (z, then lower case letters, digits and _)"; exit 1; }
  done
  [ "$ZCLAIM_DB" != "$ZCLAIM_TPL" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
  # the isolated test server only, before any connection of this run (CodeAnt on #740)
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
  ZCLAIM_FAILS=$(mktemp); ZCLAIM_ERR=$(mktemp)
  trap zclaim_cleanup EXIT
  coproc ZCLAIM_LK { exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
  ZCLAIM_LK_PID=$ZCLAIM_LK_PID
  ZCLAIM_BACKEND=$(zclaim_ask "select pg_backend_pid();") && [[ "$ZCLAIM_BACKEND" =~ ^[0-9]+$ ]] \
    || { ZCLAIM_BACKEND=""; echo "REFUSED: could not open the claim session to the test server ($ZPG_HOST port $ZPG_PORT): $(head -3 "$ZCLAIM_ERR")"; exit 1; }
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    o=$(zclaim_ask "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));") \
      || { echo "REFUSED: the claim session stopped answering while claiming $n: $(head -3 "$ZCLAIM_ERR")"; exit 1; }
    [ "$o" = t ] || { echo "REFUSED: another run is using the name $n (choose another name)"; exit 1; }
  done
  o=$(zclaim_oid "$ZCLAIM_DB") || { echo "REFUSED: could not check whether database $ZCLAIM_DB exists; nothing was dropped or made"; exit 1; }
  [ -z "$o" ] || { echo "REFUSED: database $ZCLAIM_DB already exists; this run uses only a database it makes (choose another name)"; exit 1; }
  o=$(zclaim_oid "$ZCLAIM_TPL") || { echo "REFUSED: could not check whether database $ZCLAIM_TPL exists; nothing was dropped or made"; exit 1; }
  ZCLAIM_TPL_NEW=0; [ -z "$o" ] && ZCLAIM_TPL_NEW=1
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND
  ZCLAIM_READY=1   # both names held and checked: from here on, cleanup drops what this run makes
}
zclaim_record() {   # the OIDs of what this run made, as they are now (a failed lookup records nothing)
  local o
  o=$(zclaim_oid "$ZCLAIM_DB") && ZCLAIM_DB_OID=$o
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && ZCLAIM_TPL_OID=$o; fi
  return 0; }
zclaim_build() {   # build_live.sh for this run's database; its result, with the OIDs recorded either way
  zclaim_check
  ZPG_TEMPLATE=$ZCLAIM_TPL "$ZCLAIM_REPO/tests/lib/build_live.sh" "$ZCLAIM_DB" "$@"; local rc=$?
  zclaim_record
  return $rc; }
zclaim_drop() {   # name, recorded OID, may look up by name (1 when this run claimed it before it existed)
  local o; o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
  [ -n "$o" ] || return 0
  if [ -z "$2" ]; then
    [ "$3" = 1 ] || { zclaim_fail "cleanup: $1 has no recorded OID from this run; it is kept"; return; }
  elif [ "$o" != "$2" ]; then
    zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept"; return
  fi
  zclaim_psql -c "drop database \"$1\" with (force)" > /dev/null 2>&1 \
    || { zclaim_fail "cleanup: $1 could not be dropped; drop it by this exact name"; return; }
  # gone only when the lookup itself succeeded and found nothing: a failed lookup never reads as "dropped"
  o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked after the drop; check it by this exact name"; return; }
  [ -z "$o" ] || zclaim_fail "cleanup: $1 is still there after the drop; drop it by this exact name"; }
zclaim_cleanup() {
  local rc=${ZCLAIM_STATUS:-$?} alive=0
  [ "$ZCLAIM_READY" = 1 ] && zclaim_alive && alive=1
  if [ "$ZCLAIM_READY" = 1 ] && [ "${KEEP:-}" != 1 ]; then
    [ "$alive" = 1 ] || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
    zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" "$alive"
    [ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZCLAIM_TPL" "$ZCLAIM_TPL_OID" "$alive"
  fi
  declare -F zclaim_on_exit > /dev/null && { zclaim_on_exit || zclaim_fail "the run's own cleanup failed"; }
  kill "${ZCLAIM_LK_PID:-}" 2> /dev/null
  [ -n "$ZCLAIM_FAILS" ] && [ -s "$ZCLAIM_FAILS" ] && rc=1
  [ -n "$ZCLAIM_FAILS" ] && rm -f "$ZCLAIM_FAILS" "$ZCLAIM_ERR"
  exit "$rc"; }
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop
F="$REPO/sql/zella_payment_stop_calls.sql"; RB="$REPO/sql/rollback/zella_payment_stop_calls_rollback.sql"
fp() { q "select md5(pg_get_functiondef('public.zella_call_gate(uuid)'::regprocedure)) || ',' || md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure))"; }
PROD="90a0a69e06ec14294b9eb83a4dd1da34,03ee44c36607ca56782820a30bffee82"
gate() { q "select public.zella_call_gate('$1') ->> '$2'"; }
call() { srv "select public.zella_assistant_for_call('$1', null, '$2')::text"; }
js() { python3 -I -c "import json,sys; d=json.loads(sys.argv[1]); print(d.get(sys.argv[2]))" "$2" "$1"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
enforce() { q "insert into public.platform_settings (key, value) values ('usage_enforcement', '{\"calls\": $1, \"messages\": false}') on conflict (key) do update set value = excluded.value" > /dev/null; }
fallback() { q "update public.ai_agent_configs c set escalation_rules = coalesce(c.escalation_rules, '{}'::jsonb) || jsonb_build_object('fallback_number', '$2') from public.ai_agents a where a.id = c.agent_id and a.business_id = '$1'" > /dev/null; }
calls() { q "select coalesce((select counts #>> '{$1,calls}' from public.payment_stop_events where business_id = '$A'), '0')"; }
for b in "$A" "$B"; do
  q "with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$b', 'Receptionist', true, 'receptionist') returning id)
     insert into public.ai_agent_configs (agent_id, business_id) select id, '$b' from a" > /dev/null || bad "agent $b"
done
fallback "$A" "+15125550999"; fallback "$B" "+15125550998"
q "insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'), ('$B', 'active', null)" > /dev/null || bad subscriptions
enforce false
NOGATE="'action','enforced','would_forward','would_close','usage_status','usage_reason','reason','number'"
gb() { q "select (select jsonb_object_agg(k, v) from jsonb_each(public.zella_call_gate('$B')) x(k, v) where k in ($NOGATE))::text"; }
switch true
[ "$(gate "$A" action)" = answer ] && ok "before: with the switch on, a stopped business's calls are still answered (the gap)" || bad "before $(gate "$A" action)"
GB=$(gb)
switch false
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$PROD" ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$PROD" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_calls'")" = 2 ] && ok "applies again; production's two versions archived once" || bad "twice"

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
[ "$(gb)" = "$GB" ] && [ "$(gate "$B" payment_stopped)/$(gate "$B" action)" = "false/answer" ] && R=$(call +15125550202 call-b-1) && [[ "$(js outcome "$R")" != forward ]] \
  && ok "another business: answered, its gate answer unchanged" || bad "B $(gb) vs $GB"

# no number to forward to (D-126): the polite end, one urgent alert a day
fallback "$A" ""
# CodeAnt on #679: one payment-stop answer for the record and the routing: while a call is being decided, the
# business's subscription and the stop switch can't change under it (held to the end of that call's transaction)
"${P[@]}" -c "set role service_role" -c "begin" -c "select public.zella_assistant_for_call('+15125550201', null, 'call-held-1') is not null" -c "select pg_sleep(6)" -c "commit" > /dev/null 2>&1 &
HELD=$!; sleep 2
SWW=$("${P[@]}" -c "set lock_timeout = '1s'" -c "update public.platform_settings set value = value where key = 'payment_stop_live'" 2>&1 | grep -c "lock timeout")
SUBW=$("${P[@]}" -c "set lock_timeout = '1s'" -c "update public.subscriptions set past_due_since = past_due_since where business_id = '$A'" 2>&1 | grep -c "lock timeout")
wait $HELD
[ "$SUBW/$SWW" = "1/1" ] && ok "while a call is decided, its business's subscription and the stop switch wait for it (one answer for record and route)" || bad "held: subscription $SUBW switch $SWW"
R=$(call +15125550201 call-nonum-1)
[ "$(js outcome "$R")/$(js reason "$R")" = "closed/payment_stopped" ] && [ "$(gate "$A" reason)" = no_number_to_forward_to ] && ok "no number: the call ends politely (closed)" || bad "no number: $R"
[ "$(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-nonum-1'")" = closed_payment ] && ok "recorded as closed_payment" || bad "closed delivery"
call +15125550201 call-nonum-2 > /dev/null
[ "$(q "select count(*) || '/' || min(severity) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'")" = "1/urgent" ] && ok "Zella Voice gets one urgent alert, not one per call" || bad "alert $(q "select count(*) from public.platform_alerts where kind = 'payment_stop_no_number'")"
# CodeAnt on #679: once a day per business, also after the first alert was resolved the same day
q "select public.zella_resolve_platform_alerts('payment_stop_no_number', '$A', null, 'seen')" > /dev/null
call +15125550201 call-nonum-3 > /dev/null
[ "$(q "select count(*) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'")/$(q "select count(*) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number' and status <> 'resolved'")" = "1/0" ] \
  && ok "after the alert is resolved, more calls that day raise no second alert (once a day per business)" || bad "resolved then again: $(q "select count(*) from public.platform_alerts where business_id = '$A' and kind = 'payment_stop_no_number'")"
fallback "$A" "+15125550201"
[ "$(js outcome "$(call +15125550201 call-loop-1)")" = closed ] && ok "a number that rings back into Zella Voice is never forwarded to" || bad "loop"
fallback "$A" "+15125550999"

# paying ends it at once
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
R=$(call +15125550201 call-paid-1); [[ "$(js outcome "$R")" != forward && "$(js outcome "$R")" != closed ]] && [ "$(gate "$A" payment_stopped)" = false ] && ok "paid: answered again at once" || bad "paid: $R"

# rollback
switch false
[[ "$("${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_rollback.sql" 2>&1)" == *ROLLBACK_IN_USE*zella_call_gate* ]] && ok "R12a's rollback refuses while the gate asks its check" || bad "R12a rb"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$M1" ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fp); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fp)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$PROD" ] && ok "rollback restores production's two functions exactly" || bad "rb $(fp)"
[ "$(q "select convalidated from pg_constraint where conname = 'assistant_deliveries_outcome_check'")" = f ] && [ "$(q "select count(*) from public.assistant_deliveries where outcome like '%_payment'")" -ge 3 ] \
  && ok "the call history is kept (the outcome check is back, not valid for those rows)" || bad "rb check"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$PROD" ] && ok "rollback twice" || bad "rb twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && ok "applies again after the rollback" || bad "reapply"
# an archived text runs only when it is the paired original, whole: its stored md5 and the md5 of its definition both
# production's. A changed archived definition, or a changed stored md5, is refused before anything is restored or
# deleted (ROLLBACK_DRIFT), changing nothing
ARCH() { q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_calls'"; }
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
