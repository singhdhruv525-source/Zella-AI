#!/usr/bin/env bash
# The failed payment stop, part R12e (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; D-63, D-112, D-123,
# D-125; #169 Q1), sql/zella_payment_stop_notice.sql: when a business is stopped for a failed plan payment and
# payment_stop_live is on, each of its active owners and admins gets one urgent notification (in the app, and by the
# existing email and text alerts), once per stop. While the switch is off only a dry run is recorded (ARC-8).
# Checks: before (nothing); refuses repeatable read; applies, twice; the job is created switched off and a re-run keeps
# the owner's choice; server only (signed in, signed out); while off: a dry run, no notification; while on: one
# notification for each active owner and admin, none for staff, a suspended owner or the whole business, the owner's
# says Pay now and the admin's says an owner pays, no amounts, the urgent text alert follows the person's setting, a
# staff member can't read them; never twice; batch limit; another business untouched; a new failure is a new notice;
# rollback (keeps the records), twice, applies again, without pg_cron; drift refused both ways. Lock waits (AI-12):
# every call reads subscriptions and businesses, so with a payment update held open on subscriptions the file, and with
# a call's read held open the rollback (its index and table drops), each give up with a lock timeout within seconds,
# changing nothing; lock waits read pg_locks, no sleeps.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zr13_paynotice_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr13_paynotice_tpl_$$_$RANDOM}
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
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop zella_payment_stop_automations
F="$REPO/sql/zella_payment_stop_notice.sql"; RB="$REPO/sql/rollback/zella_payment_stop_notice_rollback.sql"
FN='zella_payment_stop_notify_due(integer)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
md() { q "select md5(pg_get_functiondef('public.$FN'::regprocedure))"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_payment_stop_notify'), 'none')"; }
due() { srv "select public.zella_payment_stop_notify_due(${1:-50})"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
notices() { q "select coalesce(string_agg(mode || ':' || recipients, ',' order by mode), 'none') from public.payment_stop_notices where business_id = '$1'"; }
notes() { q "select count(*) from public.staff_notifications where business_id = '$1' and kind = 'payment_stopped'${2:+ and $2}"; }
# Lock proofs (AI-12, as #679's): a session with a run-unique application name holds its locks in an open transaction,
# fed through a FIFO so it stays open without any sleep; every wait reads pg_locks after pg_stat_clear_snapshot(),
# only for this run's own application names, for 20 seconds at most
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
lk_quick() { [[ "$(tail -1 <<< "$1")" =~ ^took\ [2-4]$ ]]; }   # gave up after the 2 second wait, within 4 seconds (as #679's)
zclaim_on_exit() { lk_end rollback; rm -rf "$LK_DIR"; return 0; }
LK_HOLD=zpn_hold_$ZCLAIM_DB; LK_RUN=zpn_ddl_$ZCLAIM_DB
IDX() { q "select to_regclass('public.subscriptions_payment_stop_idx') is not null"; }
TBL() { q "select to_regclass('public.payment_stop_notices') is not null"; }
lk_report() { echo "held $1; $(grep -m1 -E 'ERROR' <<< "$2") $(tail -1 <<< "$2"); function $(fn), index $(IDX), table $(TBL), job $(job)"; }
OWN=${U}8; ADM=${U}9; STF=ca000000-0000-0000-0000-000000000010; OLD=ca000000-0000-0000-0000-000000000011; BOWN=ca000000-0000-0000-0000-000000000012
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'own@aiphone.test', now()), ('$ADM', 'adm@aiphone.test', now()),
     ('$STF', 'stf@aiphone.test', now()), ('$OLD', 'old@aiphone.test', now()), ('$BOWN', 'bown@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status, sms_alerts) values ('$A', '$OWN', 'owner', 'active', true),
     ('$A', '$ADM', 'admin', 'active', false), ('$A', '$STF', 'staff', 'active', true), ('$A', '$OLD', 'owner', 'suspended', true),
     ('$B', '$BOWN', 'owner', 'active', true), ('$C', '$BOWN', 'owner', 'active', false);
   insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'),
     ('$B', 'active', null), ('$C', 'paused_nonpayment', now() - interval '6 days')" > /dev/null || { bad fixtures; finish; exit 1; }
switch false

[ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "before: nothing tells the business its service stopped" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 0 ] \
  && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_payment_stop_notify'")" = 1 ] \
  && ok "applies again (one job)" || bad "twice"
[ "$(job)" = "false|* * * * *|select public.zella_payment_stop_notify_due(50)" ] && ok "the job is created switched off, every minute, batch 50" || bad "job $(job)"
q "update cron.job set active = true where jobname = 'zella_payment_stop_notify'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [[ "$(job)" == true\|* ]] && ok "a re-run keeps the owner's choice for the job" || bad "rerun job $(job)"
q "update cron.job set active = false where jobname = 'zella_payment_stop_notify'" > /dev/null
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_payment_stop_notify_due(50)" 2>&1)" == *"permission denied"* ]] \
  && [[ "$("${P[@]}" -c "set role anon" -c "select public.zella_payment_stop_notify_due(50)" 2>&1)" == *"permission denied"* ]] \
  && [[ "$("${P[@]}" -c "set role authenticated" -c "select count(*) from public.payment_stop_notices" 2>&1)" == *"permission denied"* ]] \
  && ok "server only: signed in and signed out can't run it or read the record (SEC-7)" || bad "grants"

# off: a dry run only (D-125)
due > /dev/null
[ "$(notices "$A")" = "dry_run:0" ] && [ "$(notices "$C")" = "dry_run:0" ] && [ "$(notes "$A")" = 0 ] && [ "$(notes "$C")" = 0 ] \
  && ok "while off: a dry run is recorded, no notification" || bad "off $(notices "$A") $(notes "$A")"
due > /dev/null
[ "$(notices "$A")" = "dry_run:0" ] && ok "while off: one dry run per stop" || bad "off twice $(notices "$A")"
[ "$(notices "$B")" = none ] && ok "a business that isn't stopped gets nothing" || bad "B"

# on
switch true
[ "$(due 1)" = 1 ] && [ "$(notes "$C")" = 1 ] && [ "$(notes "$A")" = 0 ] && ok "batch limit: one business a run, the oldest stop first" || bad "limit $(notes "$C") $(notes "$A")"
due > /dev/null
[ "$(notices "$A")" = "dry_run:0,sent:2" ] && [ "$(notes "$A")" = 2 ] && ok "while on: one notification for each active owner and admin" || bad "on $(notices "$A") $(notes "$A")"
[ "$(notes "$A" "user_id = '$OWN'")/$(notes "$A" "user_id = '$ADM'")/$(notes "$A" "user_id = '$STF'")/$(notes "$A" "user_id = '$OLD'")/$(notes "$A" "user_id is null")" = "1/1/0/0/0" ] \
  && ok "none for staff, a suspended owner or the whole business (TEN-9)" || bad "recipients"
[ "$(notes "$A" "severity = 'urgent' and page_key = 'settings/billing/invoices' and user_id = '$OWN' and body like '%Pay now%'")" = 1 ] \
  && ok "the owner's is urgent, opens Billing and subscription, and says Pay now" || bad "owner note $(q "select page_key || ' ' || body from public.staff_notifications where user_id = '$OWN'")"
[ "$(notes "$A" "user_id = '$ADM' and body like '%An owner can pay%' and body not like '%Pay now%'")" = 1 ] && ok "the admin's says an owner can pay (the pay page is the owner's)" || bad "admin note"
[ "$(notes "$A" "(title || body) ~ '[[:digit:]\$]'")" = 0 ] && [ "$(notes "$A" "title like '%forwarded to your own phone%' and body like '%automations are paused%'")" = 2 ] \
  && ok "says calls are forwarded and automations paused; no amounts, numbers or personal data (UX-24)" || bad "words $(q "select title || ' / ' || body from public.staff_notifications where business_id = '$A' limit 1")"
[ "$(notes "$A" "user_id = '$OWN' and sms_status = 'pending'")/$(notes "$A" "user_id = '$ADM' and sms_status is null")/$(notes "$A" "delivery_status = 'pending'")" = "1/1/2" ] \
  && ok "the existing urgent channels: email for each, a text only for who turned text alerts on" || bad "channels"
[ "$("${P[@]}" -c "set request.jwt.claims to '{\"sub\": \"$STF\", \"role\": \"authenticated\"}'" -c "set role authenticated" -c "select count(*) from public.staff_notifications where kind = 'payment_stopped'")" = 0 ] \
  && [ "$("${P[@]}" -c "set request.jwt.claims to '{\"sub\": \"$OWN\", \"role\": \"authenticated\"}'" -c "set role authenticated" -c "select count(*) from public.staff_notifications where kind = 'payment_stopped'")" = 1 ] \
  && ok "in the app the owner sees one, a staff member none" || bad "rls"
due > /dev/null; due > /dev/null
[ "$(notes "$A")" = 2 ] && [ "$(notices "$A")" = "dry_run:0,sent:2" ] && ok "never twice for the same stop" || bad "dup $(notes "$A")"
[ "$(notes "$B")" = 0 ] && [ "$(notes "$C" "user_id = '$BOWN'")" = 1 ] && ok "another business untouched; each business only tells its own people (TEN-8)" || bad "cross"
# CodeAnt on #671 (P1), the same here: a past_due subscription the old daily policy job moved to grace_period, still
# unpaid, is still stopped (R12a), so the notice job finds it too
G=ca000000-0000-0000-0000-0000000000f6
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$G', 'Grace Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550196', 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$G', '$BOWN', 'owner', 'active');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$G', 'grace_period', now() - interval '8 days')" > /dev/null || bad "grace seed"
due > /dev/null
[ "$(notes "$G" "user_id = '$BOWN'")" = 1 ] && [ "$(notices "$G")" = "sent:1" ] && ok "a grace_period stop (still unpaid) gets its notice" || bad "grace $(notices "$G") $(notes "$G")"
# paid, then a new failure: a new notice
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
due > /dev/null; [ "$(notes "$A")" = 2 ] && ok "paid: nothing new" || bad "paid"
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$A'" > /dev/null
due > /dev/null; [ "$(notes "$A")" = 4 ] && ok "a new failed payment is told again" || bad "new stop $(notes "$A")"

# rollback
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fn); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fn)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = none ] && [ "$(q "select to_regclass('public.subscriptions_payment_stop_idx') is null")" = t ] \
  && [ "$(q "select count(*) from public.payment_stop_notices")" -ge 4 ] && [ "$(notes "$A")" = 4 ] \
  && ok "rollback removes the job, function and index, keeps the records and the notifications" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback twice" || bad "rb twice"
# AI-12: the file's index build takes SHARE on subscriptions, waiting for every payment update in flight; with one held
# open it gives up with a lock timeout within seconds (never queued, holding up later writes behind it), changing nothing
lk_begin "$LK_HOLD" "update public.subscriptions set status = status where business_id = '$B';"
HELD=$(lk_seen "$LK_HOLD" "l.granted and l.relation = 'public.subscriptions'::regclass and l.mode = 'RowExclusiveLock'")
OUT=$(lk_try "$F"); lk_end rollback; lk_kill "$LK_HOLD" "$LK_RUN"
[ "$HELD" = t ] && [[ "$OUT" == *"lock timeout"* ]] && lk_quick "$OUT" && [ "$(fn)|$(IDX)|$(job)" = "0|f|none" ] \
  && ok "with a payment update held open on subscriptions, the file gives up with a lock timeout within seconds, changing nothing (AI-12)" \
  || bad "file lock wait: $(lk_report "$HELD" "$OUT")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [[ "$(job)" == false\|* ]] && ok "applies again" || bad "reapply"
# AI-12: the rollback's index drop takes ACCESS EXCLUSIVE on subscriptions, which every call reads (zella_payment_stop,
# R12c); with a call's read held open it gives up with a lock timeout within seconds, never queued in front of every
# later call, changing nothing
lk_begin "$LK_HOLD" "select 1 from public.subscriptions where business_id = '$B' for share;"
HELD=$(lk_seen "$LK_HOLD" "l.granted and l.relation = 'public.subscriptions'::regclass and l.mode = 'RowShareLock'")
OUT=$(lk_try "$RB"); lk_end rollback; lk_kill "$LK_HOLD" "$LK_RUN"
[ "$HELD" = t ] && [[ "$OUT" == *"lock timeout"* ]] && lk_quick "$OUT" && [ "$(fn)|$(md)|$(IDX)|$(TBL)" = "1|$M1|t|t" ] && [[ "$(job)" == false\|* ]] \
  && ok "with a call's read held open on subscriptions, the rollback gives up with a lock timeout within seconds, changing nothing (AI-12)" \
  || bad "rollback lock wait (subscriptions): $(lk_report "$HELD" "$OUT")"
q "delete from public.payment_stop_notices" > /dev/null
# AI-12: dropping the empty record drops its foreign key to businesses, which every call reads; with a call's read of
# its business held open the rollback gives up with a lock timeout within seconds, changing nothing
lk_begin "$LK_HOLD" "select count(*) from public.businesses where id = '$B';"
HELD=$(lk_seen "$LK_HOLD" "l.granted and l.relation = 'public.businesses'::regclass and l.mode = 'AccessShareLock'")
OUT=$(lk_try "$RB"); lk_end rollback; lk_kill "$LK_HOLD" "$LK_RUN"
[ "$HELD" = t ] && [[ "$OUT" == *"lock timeout"* ]] && lk_quick "$OUT" && [ "$(fn)|$(md)|$(IDX)|$(TBL)" = "1|$M1|t|t" ] && [[ "$(job)" == false\|* ]] \
  && ok "with a call's read of its business held open, the rollback (dropping the empty record) gives up with a lock timeout within seconds, changing nothing (AI-12)" \
  || bad "rollback lock wait (businesses): $(lk_report "$HELD" "$OUT")"
nocron_cycle "$F" "$RB" && [ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "applies and rolls back without pg_cron; an empty record is dropped" || bad "nocron"
"${P[@]}" -f "$F" > /dev/null 2>&1
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
finish; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
