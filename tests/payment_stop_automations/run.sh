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
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zr12_payauto_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_payauto_tpl_$$_$RANDOM}
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh as of
# fabcdf5f (not merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database
# and template names claimed with a session advisory lock, by a claim session with a run-unique application_name,
# whether or not they exist; a failed lookup refuses; a passed-in template that exists is never rebuilt (a stale one is
# refused); OIDs recorded only under a live claim, and as soon as tests/lib/build_live.sh makes them once #740's
# build_live.sh is on main; only what this run made is dropped, by a rename to a tombstone name in one transaction with
# the name's claim and the OID check, then a drop of the tombstone; a database another run claimed or made again under
# the name is kept; a failed rename, drop or lookup, a lost claim session or a failed fingerprint fails the run; set -u
# never aborts the cleanup when Bash has unset the coprocess variables (#686). ZELLA_NAME_CLAIMED, ZELLA_NAME_CLAIM_PID,
# ZELLA_NAME_CLAIM_APP, ZELLA_NAME_CLAIM_OIDS and ZELLA_NAME_KEEP_TEMPLATE are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_APP=""; ZCLAIM_ASK_TIMEOUT=${ZCLAIM_ASK_TIMEOUT:-60}   # seconds the claim session may take to answer (a loaded server)
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null; ZCLAIM_OIDS=""   # made by zclaim_init (sourcing alone, as build_live.sh does, makes nothing)
# the claims a live session holds among the given quoted names, the session named by its process ID and its run-unique
# application_name (a reused process ID alone never matches): one row per name held, as tests/lib/build_live.sh checks
zclaim_held_sql() { local pid=$1 app=$2; shift 2; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid
     and exists (select 1 from pg_stat_activity a where a.pid = l.pid and a.application_name = '$app')"; }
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
  read -r -t "$ZCLAIM_ASK_TIMEOUT" got <&"$out" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && [ -n "${ZCLAIM_LK_PID:-}" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
  [ "$(zclaim_ask "select count(*) from ($(zclaim_held_sql "pg_backend_pid()" "$ZCLAIM_APP" "'$ZCLAIM_DB'" "'$ZCLAIM_TPL'")) h;")" = 2 ]
}
zclaim_check() {
  zclaim_alive && return 0
  unset ZELLA_NAME_CLAIMED ZELLA_NAME_CLAIM_PID ZELLA_NAME_CLAIM_APP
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
  ZCLAIM_APP="zclaim_$$_${RANDOM}_${RANDOM}_$(date +%s%N)"   # run-unique: names the claim session with its process ID
  coproc ZCLAIM_LK { PGAPPNAME=$ZCLAIM_APP exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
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
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND ZELLA_NAME_CLAIM_APP=$ZCLAIM_APP ZELLA_NAME_CLAIM_OIDS=$ZCLAIM_OIDS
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
  # only under a live claim: the claim session is seen holding both names before and after the lookups (a session-level
  # lock is never given back while its session lives, so it held them all along). Otherwise another run may have
  # claimed and made the name since this run's session died: nothing is recorded, and the run fails (tenant review)
  local o d="" t=""
  zclaim_alive || { zclaim_fail "the session holding this run's name claims has ended; nothing is recorded as this run's"; return 0; }
  o=$(zclaim_oid "$ZCLAIM_DB") && [ -n "$o" ] && d="$ZCLAIM_DB $o"
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && [ -n "$o" ] && t="$ZCLAIM_TPL $o"; fi
  zclaim_alive || { zclaim_fail "the session holding this run's name claims ended during the lookup; nothing is recorded as this run's"; return 0; }
  [ -z "$d" ] || echo "$d" >> "$ZCLAIM_OIDS"
  [ -z "$t" ] || echo "$t" >> "$ZCLAIM_OIDS"
  zclaim_note; }
zclaim_build() {   # build_live.sh for this run's database; its result, with the OIDs recorded either way
  zclaim_check
  ZPG_TEMPLATE=$ZCLAIM_TPL "$ZCLAIM_REPO/tests/lib/build_live.sh" "$ZCLAIM_DB" "$@"; local rc=$?
  zclaim_record
  return $rc; }
zclaim_drop() {   # name, recorded OID, may look up by name (1 when this run claimed it before it existed)
  local o want tomb out try renamed=0
  o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
  [ -n "$o" ] || return 0
  if [ -z "$2" ]; then
    [ "$3" = 1 ] || { zclaim_fail "cleanup: $1 has no recorded OID from this run; it is kept"; return; }
  elif [ "$o" != "$2" ]; then
    zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept"; return
  fi
  want=${2:-$o}   # the recorded OID, or (claim live, name new before the claim) the one under the name now
  [[ "$want" =~ ^[0-9]+$ ]] || { zclaim_fail "cleanup: $1 has no usable OID ('$want'); it is kept"; return; }
  # a tombstone name only this run uses (the claimed name, the OID, the claim session's process; at most 63 characters)
  tomb="${1}_zd${want}_${ZCLAIM_BACKEND:-$$}"
  # In one transaction: the name's claim, then a rename by name, then the OID now under the tombstone name. A claim
  # another session holds (not this run's own live claim session, matched by process ID and application_name) raises
  # ZCLAIM_NAME_HELD: another run has the name now, so the database is kept, even with this run's OID (a template that
  # run is using). Another OID (the database was dropped and made again under the name) raises ZCLAIM_NOT_OURS. Either
  # way the rename rolls back and that database is kept. A
  # rename needs no other session in the database ("being accessed by other users"): this run's sessions there, found
  # by the OID, never by the name, are ended first, and a busy rename is tried again, five times at most
  for try in 1 2 3 4 5; do
    zclaim_psql -c "select pg_terminate_backend(pid) from pg_stat_activity where datid = $want and pid <> pg_backend_pid()" > /dev/null 2>&1
    out=$(zclaim_psql -c "do \$z\$ begin
        if not pg_try_advisory_xact_lock(hashtextextended('zella_test_db:' || '$1', 0))
           and not exists ($(zclaim_held_sql "${ZCLAIM_BACKEND:-0}" "$ZCLAIM_APP" "'$1'")) then
          raise exception 'ZCLAIM_NAME_HELD';
        end if;
        execute format('alter database %I rename to %I', '$1', '$tomb');
        if (select oid from pg_database where datname = '$tomb') is distinct from $want::oid then
          raise exception 'ZCLAIM_NOT_OURS';
        end if;
        execute format('alter database %I is_template false', '$tomb');
      end \$z\$" 2>&1) && { renamed=1; break; }
    [[ "$out" == *ZCLAIM_NAME_HELD* ]] && { zclaim_fail "cleanup: $1 is claimed by another run now (this run's claim session ended); it is kept"; return; }
    [[ "$out" == *ZCLAIM_NOT_OURS* ]] && { zclaim_fail "cleanup: $1 is not the database this run made (made $want; it was made again under the name); it is kept"; return; }
    if [[ "$out" == *"does not exist"* ]]; then   # gone meanwhile: fine only when a lookup that succeeded says so
      o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
      [ -n "$o" ] || return 0
      [ "$o" = "$want" ] || { zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $want); it is kept"; return; }
    fi
    [[ "$out" == *"being accessed by other users"* ]] && sleep 0.2
  done
  [ "$renamed" = 1 ] || { zclaim_fail "cleanup: $1 (OID $want) could not be renamed for its drop: $(echo "$out" | head -1); drop it by this exact name"; return; }
  zclaim_psql -c "drop database \"$tomb\" with (force)" > /dev/null 2>&1 \
    || { zclaim_fail "cleanup: $1 (OID $want, now named $tomb) could not be dropped; drop it by that name"; return; }
  # gone only when the lookup itself succeeded and found no database with that OID: a failed lookup is never "dropped"
  o=$(zclaim_psql -c "select count(*) from pg_database where oid = $want") \
    || { zclaim_fail "cleanup: $1 (OID $want, now named $tomb) could not be checked after the drop; check it by that name"; return; }
  [ "$o" = 0 ] || zclaim_fail "cleanup: $1 (OID $want, now named $tomb) is still there after the drop; drop it by that name"; }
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
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop
F="$REPO/sql/zella_payment_stop_automations.sql"; RB="$REPO/sql/rollback/zella_payment_stop_automations_rollback.sql"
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
# off: a dry run
[ "$(only "$A")/$(sms "$A")" != "t/message_only" ] && [ "$(only "$A")" = f ] && [ "$(autos dry_run)" -ge 1 ] && ok "while off: nothing changes for the stopped business, counted as a dry run" || bad "off $(autos dry_run)"
[ "$(state "$MA" paused)" = false ] && ok "while off: its members see no pause" || bad "state off"
# on
switch true
[ "$(sms "$A")/$(email "$A")" = "message_only/message_only" ] && ok "while on: the stopped business's text and email are refused (message_only)" || bad "on $(sms "$A") $(email "$A")"
[ "$(autos stopped)" -ge 2 ] && ok "each check is counted as stopped" || bad "count stopped"
[ "$(sms "$B")" != message_only ] && [ "$(only "$B")" = f ] && ok "another business isn't affected" || bad "B"
[ "$(only "$C")" = t ] && [ "$(sms "$C")" = message_only ] && ok "a business in message only still is" || bad "C"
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
exit "$ZCLAIM_STATUS"
