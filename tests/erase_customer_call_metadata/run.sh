#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_call_metadata on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (PR #680, #684, #686 and the earlier follow ups), on production's version of
# zella_erase_customer and on main's pending #215, #223 and both. The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
# changed function exactly (definition, owner, grants). late.sql and late_race.sh check D-232 (late details for an
# erased customer are thrown away), with the erased customer's row taking no new personal detail. link_race.sh (erasure
# first): a report for an unlinked call, a lead form and a callback request from the customer's number bring nothing
# back. With calls or customers erased, the rollback refuses (ROLLBACK_BLOCKED); rollback_race.sh: a rollback during an
# erasure waits for it and then refuses. The "after #728" cases start from #728's versions (#686's as_728.sql). Run-unique database and
# template names, claimed for the whole run (#740's name claim, inline); only what the run made is dropped, by its OID.
# claim_test.sh: the run when its name claim session is lost.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_cm_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_cm_tpl_$$_$RANDOM}
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh as of
# 7fc94bd1 (not merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database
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
  # In one transaction, in this order: the name's claim; the OID under the name; only then the sessions in the database
  # ended; the rename by name; the OID now under the tombstone name. A claim another session holds (not this run's own
  # live claim session, matched by process ID and application_name) raises ZCLAIM_NAME_HELD before anything else is
  # done: another run has the name now, so the database is kept, even with this run's OID (a template that run is
  # using), and that run's sessions in it are never ended (the tenant review of fabcdf5f). Another OID under the name
  # (the database was dropped and made again under it) raises ZCLAIM_NOT_OURS, also before any session is ended. Either
  # way the rename rolls back and that database is kept. A rename needs no other session in the database ("being
  # accessed by other users"; it waits up to 5 seconds for them to go): once the claim and the OID are confirmed as this
  # run's, the sessions in it, found by the OID, never by the name, are ended, and a busy rename is tried again, five
  # times at most
  for try in 1 2 3 4 5; do
    out=$(zclaim_psql -c "do \$z\$ begin
        if not pg_try_advisory_xact_lock(hashtextextended('zella_test_db:' || '$1', 0))
           and not exists ($(zclaim_held_sql "${ZCLAIM_BACKEND:-0}" "$ZCLAIM_APP" "'$1'")) then
          raise exception 'ZCLAIM_NAME_HELD';
        end if;
        if not exists (select 1 from pg_database where datname = '$1') then raise exception 'ZCLAIM_GONE'; end if;
        if (select oid from pg_database where datname = '$1') is distinct from $want::oid then
          raise exception 'ZCLAIM_NOT_OURS';
        end if;
        perform pg_terminate_backend(pid) from pg_stat_activity where datid = $want::oid and pid <> pg_backend_pid();
        execute format('alter database %I rename to %I', '$1', '$tomb');
        if (select oid from pg_database where datname = '$tomb') is distinct from $want::oid then
          raise exception 'ZCLAIM_NOT_OURS';
        end if;
        execute format('alter database %I is_template false', '$tomb');
      end \$z\$" 2>&1) && { renamed=1; break; }
    [[ "$out" == *ZCLAIM_NAME_HELD* ]] && { zclaim_fail "cleanup: $1 is claimed by another run now (this run's claim session ended); it is kept"; return; }
    [[ "$out" == *ZCLAIM_NOT_OURS* ]] && { zclaim_fail "cleanup: $1 is not the database this run made (made $want; it was made again under the name); it is kept"; return; }
    if [[ "$out" == *ZCLAIM_GONE* || "$out" == *"does not exist"* ]]; then   # gone meanwhile: fine only when a lookup that succeeded says so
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
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_call_metadata.sql"
RB="$REPO/sql/rollback/zella_erase_customer_call_metadata_rollback.sql"
FLOW="$REPO/tests/erase_customer_call_metadata/flow.sql"
LATE="$REPO/tests/erase_customer_call_metadata/late.sql"
EVERYTHING="$REPO/tests/erase_customer_everything/flow.sql"
STACK="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql sql/zella_erase_customer_everything.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
FNS="'zella_erase_customer', 'zella_erase_customer_records', 'zella_erased_customer_row_guard', 'zella_reconcile_call', 'zella_record_call_result', 'zella_record_call_status', 'zella_record_inbound_call'"
# a fingerprint that could not be read fails the run (never two empty reads compared as equal)
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ($FNS) order by p.proname" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ($FNS)" \
  || zclaim_fail "the functions' md5s could not be read"; }
# this file's versions of the provider's late writers (the D-232 fence), in name order
# (after the row guard, 06fdfebae78fa20940d6a49ce9456dca, which sorts before them)
LATE_FNS="06fdfebae78fa20940d6a49ce9456dca 5c1dd2c5d4b24c8f13aee8c7afec9cf6 c04ea71c946470da8a9bc709a4bf7088 4b9b7bacbf9dd67a289a5b889fba3811 97b7cf92e71d29f87b4396c9232ac46b"

# label | files of main's pending versions | md5 of zella_erase_customer and zella_erase_customer_records after this file
# (then the three late writers, $LATE_FNS)
# ("+728": zella_erase_customer and zella_receive_inbound_email made #728's versions first, by #728's own edits,
# tests/erase_customer_everything/as_728.sql, then #686)
cases=(
  "production|                                                                                      |4897a9642fe7f31498602ce9081ae84f 0184108cd86c06e9a09b049ebafd76c9 $LATE_FNS"
  "with #215|sql/zella_erase_customer_resolution_note.sql                                           |68d8430c5ae02ca854091747063ee719 0184108cd86c06e9a09b049ebafd76c9 $LATE_FNS"
  "with #223|sql/zella_customer_erasure_hold.sql                                                    |7a979a8562de6629cb51330a63f7e58a 0184108cd86c06e9a09b049ebafd76c9 $LATE_FNS"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql|0bb61f0be7e5e1dd13023d36e9647336 0184108cd86c06e9a09b049ebafd76c9 $LATE_FNS"
  "production, after #728|+728                                                                       |5ce4801f6093be6eee191d6f3df6481e 0184108cd86c06e9a09b049ebafd76c9 $LATE_FNS"
  "with #215 and #223, after #728|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql +728|df01f0a37a48a2ec1ab54a8f52942bbf 0184108cd86c06e9a09b049ebafd76c9 $LATE_FNS"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want <<< "$c"; want=$(echo $want)
  { zclaim_check; zclaim_build > /dev/null; } || { bad "$label: build"; continue; }
  # #728's versions come after #684's files (the two it stacks on) and before #686's
  for f in $pre $STACK; do
    case "$f" in
      +728) continue ;;
      sql/zella_erase_customer_everything.sql) [[ " $pre " == *" +728 "* ]] && { q -f "$REPO/tests/erase_customer_everything/as_728.sql" > /dev/null || bad "$label: #728's versions"; } ;;
    esac
    q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"
  done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the flow fails" || bad "$label: flow before the file: $out"
  out=$(q -f "$LATE" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file a late report writes back onto an erased call (D-232)" || bad "$label: late before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(md5s)" = "$want" ] && ok "$label: new versions $want" || bad "$label: md5 $(md5s)"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: calls.metadata keeps only the trigger keys; no second charge, no missed-call flag, no new callback; other customer and business untouched" || bad "$label: flow: $out"
  out=$(q -f "$LATE" 2>&1) && ok "$label: a late status event, report, reconciliation or callback result for an erased customer writes nothing; their open callbacks are closed; a neighbour's still get theirs (D-232)" || bad "$label: late: $out"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly" || bad "$label: rollback drift"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# a report that arrives while the erasure runs waits for it and is thrown away (late_race.sh)
{ zclaim_check; zclaim_build > /dev/null; } && for f in $STACK sql/zella_erase_customer_call_metadata.sql; do q -f "$REPO/$f" > /dev/null; done || bad "build for the race"
# the rollback never runs while an erasure that will mark its customer's calls is in flight (rollback_race.sh): first,
# while no call is erased under the file yet
out=$(bash "$REPO/tests/erase_customer_call_metadata/rollback_race.sh" "$DB" 2>&1); [ "$out" = RB_RACE_OK ] && ok "a rollback that comes while an erasure holds its customer waits for it, then refuses (ROLLBACK_BLOCKED)" || bad "rollback race: $out"
out=$(bash "$REPO/tests/erase_customer_call_metadata/late_race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "a report arriving during the erasure waits for it and writes nothing (D-232)" || bad "late race: $out"
out=$(bash "$REPO/tests/erase_customer_call_metadata/callback_race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "a callback result arriving during the erasure waits for it and writes nothing; the callback is closed (D-232)" || bad "callback race: $out"
# erasure first: a report for a call not yet linked to anyone, a lead form and a callback request, each from the
# customer's number while the erasure runs (link_race.sh): nothing about the customer comes back
out=$(bash "$REPO/tests/erase_customer_call_metadata/link_race.sh" "$DB" call 2>&1); [ "$out" = LINK_RACE_OK ] && ok "a report for an unlinked call from the customer's number during the erasure waits, then records the call unlinked: no link, last contact, callback or lead" || bad "link race (call): $out"
out=$(bash "$REPO/tests/erase_customer_call_metadata/link_race.sh" "$DB" lead 2>&1); [ "$out" = LINK_RACE_OK ] && ok "a lead form matching the customer during the erasure waits, then is refused (CUSTOMER_ERASED); its note never reaches the erased row" || bad "link race (lead): $out"
out=$(bash "$REPO/tests/erase_customer_call_metadata/link_race.sh" "$DB" callback 2>&1); [ "$out" = LINK_RACE_OK ] && ok "a callback request matching the customer during the erasure waits, then is refused (CUSTOMER_ERASED); nothing kept" || bad "link race (callback): $out"
# calls were erased under the file (the races above): the rollback refuses, since it would put back the late writers
# that ignore the erased mark, and a late report could write the caller's details back (CodeAnt on #690); nothing changes
before=$(snapshot); n=$(q -c "select count(*) from public.calls where metadata ->> 'erased' = 'true'")
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED: $n erased call(s)"* && "$n" -gt 0 && "$(snapshot)" == "$before" ]] \
  && ok "with $n erased call(s), the rollback refuses (ROLLBACK_BLOCKED, naming the count), nothing changes" || bad "rollback while erased calls exist ($n): $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out")"

# an erased customer with no call: the rollback still refuses (the row guard keeps a lead form's note off the erased row;
# the count is the server's 'customer_erased' audit records), nothing changes
{ zclaim_check; zclaim_build > /dev/null; } && for f in $STACK sql/zella_erase_customer_call_metadata.sql; do q -f "$REPO/$f" > /dev/null; done || bad "build for the callless erasure"
q > /dev/null <<'SQL' || bad "callless erasure setup"
do $$ declare biz uuid; o uuid := gen_random_uuid(); t uuid; begin
  insert into auth.users (id, email, email_confirmed_at) values (o, 'cm-nocall-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'No call erasure', id, true from public.industries limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'NOCALLSECRET', '+15555550188') returning id into t;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, t);
end $$;
SQL
before=$(snapshot); out=$(q -f "$RB" 2>&1)
[[ "$out" == *"ROLLBACK_BLOCKED: 0 erased call(s) and 1 erased customer(s)"* && "$(snapshot)" == "$before" ]] \
  && ok "with an erased customer and no erased call, the rollback refuses (ROLLBACK_BLOCKED), nothing changes" || bad "rollback with an erased customer only: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out")"

# guards: without the files it stacks on, on an unknown version and outside read committed, nothing changes
{ zclaim_check; zclaim_build > /dev/null; } || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without the files it stacks on (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_call_metadata: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
