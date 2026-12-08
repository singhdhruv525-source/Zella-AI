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
DB=${DB:-zr12_paycalls_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_paycalls_tpl_$$_$RANDOM}
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh as of
# efdd987f (not merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database
# and template names claimed with a session advisory lock whether or not they exist; a failed lookup refuses; a passed-in
# template that exists is never rebuilt (a stale one is refused); the OIDs recorded after every build, a failed one
# included, and as soon as tests/lib/build_live.sh makes them once #740's build_live.sh is on main; only what this run
# made is dropped, by its OID, and a drop counts only when a successful lookup finds the name gone; a failed drop, a
# lost claim session or a failed fingerprint fails the run; set -u never aborts the cleanup when Bash has unset the
# coprocess variables (#686). ZELLA_NAME_CLAIMED, ZELLA_NAME_CLAIM_PID, ZELLA_NAME_CLAIM_OIDS and
# ZELLA_NAME_KEEP_TEMPLATE are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null; ZCLAIM_OIDS=""   # made by zclaim_init (sourcing alone, as build_live.sh does, makes nothing)
# the claims a live session (pid) holds among the given quoted names: one row per name held, as tests/lib/build_live.sh
# checks (a granted lock of a session that is still in pg_stat_activity)
zclaim_held_sql() { local pid=$1; shift; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid
     and exists (select 1 from pg_stat_activity a where a.pid = l.pid)"; }
# the build fingerprint tests/lib/build_live.sh stamps on a template (its comment): the md5 of the schema baseline,
# sql/MANIFEST and every file it lists, first 12 characters; fails when an input can't be read. build_live.sh uses it too
zclaim_inputs() {
  local - f files=("$ZCLAIM_REPO"/sql/baseline/*.sql "$ZCLAIM_REPO/sql/MANIFEST"); set -o pipefail
  while read -r f; do files+=("$ZCLAIM_REPO/sql/$f.sql"); done < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$ZCLAIM_REPO/sql/MANIFEST" | grep -v '^$')
  cat "${files[@]}" | md5sum | cut -c1-12; }
zclaim_psql() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres "$@"; }
zclaim_fail() { [ -z "$ZCLAIM_FAILS" ] || echo "$*" >> "$ZCLAIM_FAILS"; echo "FAIL $*"; }
zclaim_oid() { zclaim_psql -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
zclaim_ask() {   # one statement on the claim session; prints its one-line answer, or fails when the session didn't answer
  # Bash unsets ZCLAIM_LK (and ZCLAIM_LK_PID) once the coprocess has exited: never expanded bare, so set -u can't abort
  # here (#686). Always called inside $(...): a pipe closed by a dead psql (SIGPIPE) ends only that command
  # substitution, never the run (Bash closes a coprocess's descriptors in a ( ) subshell, so the write can't go there)
  local got="" in=${ZCLAIM_LK[1]:-} out=${ZCLAIM_LK[0]:-}
  [ -n "$in" ] && [ -n "$out" ] || return 1
  { printf '%s\n' "$1" >&"$in"; } 2> /dev/null || return 1
  read -r -t 10 got <&"$out" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && [ -n "${ZCLAIM_LK_PID:-}" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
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
  ZCLAIM_FAILS=$(mktemp); ZCLAIM_ERR=$(mktemp); ZCLAIM_OIDS=$(mktemp)
  trap zclaim_cleanup EXIT
  coproc ZCLAIM_LK { exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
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
  if [ "$ZCLAIM_TPL_NEW" = 0 ]; then
    # a template passed in that exists is used as it is, never rebuilt (#292's check; CodeAnt on #740): build_live.sh
    # drops and rebuilds a template whose fingerprint isn't the current inputs', so a stale one is refused here, before
    # any build, and left as it is; ZELLA_NAME_KEEP_TEMPLATE makes build_live.sh refuse to rebuild it as well
    local want have
    want=$(zclaim_inputs) || { echo "REFUSED: could not compute the build inputs' fingerprint; nothing was dropped or made"; exit 1; }
    have=$(zclaim_psql -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$ZCLAIM_TPL'") \
      || { echo "REFUSED: could not read the fingerprint of the template $ZCLAIM_TPL; nothing was dropped or made"; exit 1; }
    [ "$have" = "$want" ] || { echo "REFUSED: the template $ZCLAIM_TPL is stale (fingerprint '$have', the inputs are $want); it was passed in, so it is used as it is, never rebuilt: choose a new template name, or drop it yourself"; exit 1; }
    export ZELLA_NAME_KEEP_TEMPLATE=$ZCLAIM_TPL
  fi
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND ZELLA_NAME_CLAIM_OIDS=$ZCLAIM_OIDS
  ZCLAIM_READY=1   # both names held and checked: from here on, cleanup drops what this run makes
}
zclaim_note() {   # the OIDs in this run's record (ZCLAIM_OIDS: "<name> <oid>" lines, written by build_live.sh as it makes
  # each database and by zclaim_record): the last one of each name counts
  local n o
  [ -n "$ZCLAIM_OIDS" ] && [ -f "$ZCLAIM_OIDS" ] || return 0
  while read -r n o; do
    [[ "$o" =~ ^[0-9]+$ ]] || continue
    [ "$n" = "$ZCLAIM_DB" ] && ZCLAIM_DB_OID=$o
    [ "$n" = "$ZCLAIM_TPL" ] && [ "$ZCLAIM_TPL_NEW" = 1 ] && ZCLAIM_TPL_OID=$o
  done < "$ZCLAIM_OIDS"
  return 0; }
zclaim_record() {   # the OIDs of what this run made, as they are now (a failed lookup records nothing new)
  local o
  o=$(zclaim_oid "$ZCLAIM_DB") && [ -n "$o" ] && echo "$ZCLAIM_DB $o" >> "$ZCLAIM_OIDS"
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && [ -n "$o" ] && echo "$ZCLAIM_TPL $o" >> "$ZCLAIM_OIDS"; fi
  zclaim_note; }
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
  zclaim_note   # what build_live.sh made, though the script never got to record it (a build that stopped, an exit)
  if [ "$ZCLAIM_READY" = 1 ] && [ "${KEEP:-}" != 1 ]; then
    [ "$alive" = 1 ] || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
    zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" "$alive"
    [ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZCLAIM_TPL" "$ZCLAIM_TPL_OID" "$alive"
  fi
  declare -F zclaim_on_exit > /dev/null && { zclaim_on_exit || zclaim_fail "the run's own cleanup failed"; }
  [ -n "${ZCLAIM_LK_PID:-}" ] && kill "$ZCLAIM_LK_PID" 2> /dev/null
  [ -n "$ZCLAIM_FAILS" ] && [ -s "$ZCLAIM_FAILS" ] && rc=1
  [ -n "$ZCLAIM_FAILS" ] && rm -f "$ZCLAIM_FAILS" "$ZCLAIM_ERR" "$ZCLAIM_OIDS"
  exit "$rc"; }
# Until #740's build_live.sh (which checks the claims) is on main, build_live.sh checks only its own file locks, so this
# run also holds them on both names for the whole run, as #291's harness does: a build of either name elsewhere waits for
# this run instead of dropping it. This run's own build takes its file locks in a private directory, so it doesn't wait
# on these (CodeAnt nitpick on #679).
ZBUILD_LOCKS=""
zhold_build_locks() { local n fd
  mkdir -p "${ZPG_LOCK_DIR:-/tmp/zella-build-live-locks}" || { echo "REFUSED: no lock directory"; exit 1; }
  for n in $(printf '%s\n' "$ZCLAIM_DB" "$ZCLAIM_TPL" | sort -u); do
    exec {fd}> "${ZPG_LOCK_DIR:-/tmp/zella-build-live-locks}/$n.lock" && flock -w 600 "$fd" \
      || { echo "REFUSED: could not take build_live's lock on $n within 10 minutes (another build holds it)"; exit 1; }
  done
  ZBUILD_LOCKS=$(mktemp -d); }
zclaim_on_exit() { [ -z "$ZBUILD_LOCKS" ] || rm -rf "$ZBUILD_LOCKS"; return 0; }
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zhold_build_locks; export ZPG_LOCK_DIR=$ZBUILD_LOCKS   # tests/lib/aiphone_fixtures.sh runs build_live.sh
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop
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
zclaim_on_exit() { lk_end rollback; rm -rf "$LK_DIR"; [ -z "$ZBUILD_LOCKS" ] || rm -rf "$ZBUILD_LOCKS"; return 0; }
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
GB=$(gb); CKP=$(CK)   # the outcome check as production has it
BPRE=$(call +15125550202 call-b-0)   # production's answer for the unaffected business
switch false
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$PROD" ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$PROD" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_calls'")" = 2 ] && ok "applies again; production's two versions archived once" || bad "twice"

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
# (the gate's answer; this fixture's assistant has no published version, so not_ready with the same problems), recorded
# the same way; not only "not forwarded", so a call closed by mistake fails here too
R=$(call +15125550202 call-b-1)
[ "$(gb)" = "$GB" ] && [ "$(gate "$B" payment_stopped)/$(gate "$B" payment_enforced)/$(gate "$B" action)" = "false/false/answer" ] \
  && [ "$(js ok "$BPRE")/$(js outcome "$BPRE")" = "False/not_ready" ] && [ "$R" = "$BPRE" ] \
  && [ "$(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-b-1'")" = not_ready ] \
  && ok "another business: its call gets exactly production's answer (not_ready, recorded as such), its gate answer unchanged" || bad "B $(gb) vs $GB; before $BPRE; now $R"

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
