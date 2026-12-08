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
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zr12_payauto_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_payauto_tpl_$$_$RANDOM}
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
finish; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
