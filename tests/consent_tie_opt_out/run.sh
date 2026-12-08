#!/usr/bin/env bash
# An opt-out wins a tie in every latest-consent lookup (owner decision D-247; NN-8): sql/zella_consent_tie_opt_out.sql
# on production's state, and sql/zella_consent_tie_callbacks.sql on top of the messaging safety order, on ISOLATED
# copies of production's database (tests/lib/build_live.sh), never production (QA-1). Made up data (SEC-4). Checks for
# each file: the behavior fails before it and passes after; read committed only; applies twice; grants and owners
# unchanged; drift stops the file and the rollback; the rollback refuses a missing archived original; the rollback is
# exact, twice; the finding is back; the file applies again. Then, with sql/zella_merge_keeps_opt_out.sql too, every
# function that reads contact_consents orders an opt-out first at the same recorded_at (one rule, ARC-7).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/consent_tie_opt_out"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
RID=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-8)   # run-unique default names
DB=${ZTEST_DB:-zcto_$RID}; DB2="${DB}_cw"; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcto_tpl_$RID}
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
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# every name this run derives from DB, checked before anything is built (CodeAnt on #728): a long ZTEST_DB whose
# longest derived name passes the guard's limit is refused here, never part way through the suite
for n in "$DB2" "${DB}_cm" "${DB}_fl" "${DB}_prod" "${DB}_ord" "${DB}_lk"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_consent_tie_opt_out.sql"; R="$REPO/sql/rollback/zella_consent_tie_opt_out_rollback.sql"
MC="$REPO/sql/zella_consent_tie_callbacks.sql"; RC="$REPO/sql/rollback/zella_consent_tie_callbacks_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# this run's own databases (handoff rule 8; CodeAnt-prep review on #728): DB and the template are claimed for the whole
# run above (zclaim_init), and every name derived from DB is claimed on the same session before anything is built
# (zclaim_more), so a second run given the same ZTEST_DB is refused before it builds anything. Each claimed name must
# be absent (this run makes every database it uses); its OID is recorded after every build, a failed one included, and
# only a database with its recorded OID is ever dropped, after its test or at exit (zclaim_drop); a failed lookup, a
# failed drop or a database left under a claimed name without a recorded OID fails the run (QA-1)
declare -A MADE=() CLAIMED=()
zclaim_more() { # name...: claimed on this run's claim session, and absent
  local n o
  for n in "$@"; do
    o=$(zclaim_ask "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));") \
      || { echo "REFUSED: the claim session stopped answering while claiming $n"; exit 1; }
    [ "$o" = t ] || { echo "REFUSED: another run is using the name $n (use another ZTEST_DB)"; exit 1; }
    o=$(zclaim_oid "$n") || { echo "REFUSED: could not check whether database $n exists; nothing was dropped or made"; exit 1; }
    [ -z "$o" ] || { echo "REFUSED: database $n already exists; this run uses only databases it makes (use another ZTEST_DB)"; exit 1; }
    CLAIMED[$n]=1
  done; }
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
blive() { # db: tests/lib/build_live.sh onto a name this run claimed, from its own template; the OID recorded either way
  local rc o
  if [ "$1" = "$DB" ]; then zclaim_build; rc=$?
  else
    [ -n "${CLAIMED[$1]:-}" ] || { echo "FAIL $1 is not a name this run claimed" >&2; return 1; }
    zclaim_check
    ZPG_TEMPLATE=$ZCLAIM_TPL "$REPO/tests/lib/build_live.sh" "$1"; rc=$?
    zclaim_record   # the template, when this build made it
    o=$(zclaim_oid "$1") && [[ "$o" =~ ^[0-9]+$ ]] && MADE[$1]=$o
  fi
  return $rc
}
dropmade() { # db (a derived name): dropped only while it is the very database this run made (its recorded OID)
  zclaim_drop "$1" "${MADE[$1]:-}" 0; unset "MADE[$1]"; }
zclaim_on_exit() { # the derived names, after the claim's own cleanup of DB and the template (KEEP=1 keeps them)
  local d; [ "${KEEP:-}" = 1 ] && return 0
  for d in "${!CLAIMED[@]}"; do dropmade "$d"; done; }
zclaim_more "$DB2" "${DB}_cm" "${DB}_fl" "${DB}_prod" "${DB}_ord" "${DB}_lk"
# the messaging safety base (live switches #730 and contact window #731 before the tie files; ruling on #728, CodeAnt
# 4835721674): bbase builds a copy and applies it
. "$REPO/tests/lib/messaging_safety_base.sh"
bbase() { blive "$1" && zella_messaging_safety_base "$1"; }
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
msg() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1; }
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
# a fingerprint that can't be read fails the run (#292's run.sh; CodeAnt-prep review on #728): piped straight into
# md5sum, two failed reads hashed alike and an "unchanged" check passed vacuously. The failure is recorded (zclaim_fail,
# so the run fails), and the value given back is unique, so it matches nothing
fp() { local out; if out=$("${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" 2> /dev/null) && [ -n "$out" ]; then
    printf '%s\n' "$out" | md5sum | cut -c1-32
  else zclaim_fail "the structure fingerprint of $1 could not be read; every check comparing it is void" >&2; echo "FP_FAILED_${RANDOM}_${RANDOM}_$(date +%s%N)"; fi; }
# waits until the session named $2 (a run-unique application_name) holds a granted lock on public.customers in database
# $1, read from pg_locks after pg_stat_clear_snapshot(), so a lock check starts only once its holder has the lock (no
# sleeps; backend review on #728); prints 1 once held, 0 if not within 600 reads
held_on_customers() { local i n
  for i in $(seq 1 600); do
    n=$(q "$1" "select pg_stat_clear_snapshot(); select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '$2' and l.granted and l.relation = 'public.customers'::regclass")
    [ "$n" -ge 1 ] 2> /dev/null && { echo 1; return 0; }
  done; echo 0; }
behavior() { "${P[@]}" -d "$1" -f "$HERE/$2" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
acl() { q "$1" "select string_agg(p.oid::regprocedure::text || '=' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by p.oid::regprocedure::text) from pg_proc p where p.oid = any (array[$2])"; }
F3="'public.zella_can_contact(uuid,uuid,text,text)'::regprocedure, 'public.zella_unsubscribe_email(text)'::regprocedure, 'public.zella_admin_contact_lookup(uuid,text,text)'::regprocedure"
FC="'public.zella_claim_callbacks(integer)'::regprocedure"

# --- sql/zella_consent_tie_opt_out.sql on the messaging safety base (production's state first, where it refuses)
blive "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
# it needs sql/zella_merge_ledger.sql (shared with #726): before that, it refuses, naming it, and changes nothing
l0=$(fp "$DB")
[ "$("${P[@]}" -d "$DB" -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: apply sql/zella_merge_ledger.sql first" ] && [ "$(fp "$DB")" = "$l0" ] \
  && ok "before sql/zella_merge_ledger.sql it refuses, naming that file, changing nothing" || bad "ledger dependency guard"
[ "$(err "$DB" "$REPO/sql/zella_merge_ledger.sql")" = "" ] || { echo "FAIL apply sql/zella_merge_ledger.sql"; exit 1; }
# on production's state (live switches and contact window not applied) both tie files refuse, naming the files to apply
# first, and change nothing (ruling on #728, CodeAnt 4835721674: those files change zella_claim_callbacks from
# production's version only, so the tie files go after them)
l1=$(fp "$DB")
[ "$(msg "$DB" "$MC")" = "VERSION_MISMATCH: apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first" ] && [ "$(fp "$DB")" = "$l1" ] \
  && ok "the callbacks file refuses on production's zella_claim_callbacks, naming the files to apply first, changing nothing" || bad "callbacks file on production: $(msg "$DB" "$MC")"
[ "$(msg "$DB" "$M")" = "VERSION_MISMATCH: apply sql/zella_live_switches.sql (#730), then sql/zella_contact_window.sql (#731) first (zella_claim_callbacks is production's or live switches' version)" ] && [ "$(fp "$DB")" = "$l1" ] \
  && ok "this file refuses on production's zella_claim_callbacks, naming live switches and contact window, changing nothing" || bad "this file on production: $(msg "$DB" "$M")"
zella_messaging_safety_base "$DB" || { echo "FAIL the messaging safety base"; exit 1; }
before=$(fp "$DB"); before_acl=$(acl "$DB" "$F3")
case "$(behavior "$DB" behavior.sql)" in *FAILED*) ok "the behavior fails on the messaging safety base as it is (a tie is left to chance)";; *) bad "the behavior didn't fail without the file";; esac
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
[ "$(err "$DB" "$M")" = "" ] && ok "applies on the messaging safety base" || bad "apply: $(msg "$DB" "$M")"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
[ "$(acl "$DB" "$F3")" = "$before_acl" ] && ok "grants and owners of the three functions unchanged" || bad "grants changed"
[ "$(q "$DB" "select bool_or(has_function_privilege(r, 'public.zella_consent_latest(uuid,uuid,text,text,text,text)', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")" = f ] \
  && ok "zella_consent_latest (the shared effective-consent rule) is server only" || bad "helper grants"
case "$(behavior "$DB" behavior.sql)" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB" behavior.sql)";; esac
F="'public.zella_unsubscribe_email(text)'::regprocedure"
def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($F)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($F), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] \
  && ok "one changed function stops the file (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drift"
printf '%s;\n' "$def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift check"
q "$DB" "create table public.zz_cto as select * from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature like '%can_contact%'; delete from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature like '%can_contact%'" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses a missing archived original (ROLLBACK_DRIFT), changing nothing" || bad "missing archive"
q "$DB" "insert into public.zella_function_archive select * from public.zz_cto; drop table public.zz_cto" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not undo the archive case"
# a PL/pgSQL function that calls zella_evidence_uuid in capitals and with a space before the bracket (CodeAnt on #728):
# the rollback still sees it and keeps the helper, so the caller keeps working; once the caller is gone the helper goes
q "$DB" "create function public.zz_upper_caller(e jsonb) returns uuid language plpgsql as \$f\$ begin return PUBLIC.ZELLA_EVIDENCE_UUID (e, 'k'); end \$f\$" > /dev/null
U1=$(q "$DB" "select gen_random_uuid()")
e1=$(err "$DB" "$R")
[ -z "$e1" ] && [ "$(q "$DB" "select public.zz_upper_caller(jsonb_build_object('k', '$U1'))")" = "$U1" ] \
  && ok "the rollback keeps zella_evidence_uuid while a function calls it in capitals with a space (PUBLIC.ZELLA_EVIDENCE_UUID (...)), and that caller still works" \
  || bad "uppercase caller: rollback [$e1] caller [$(q "$DB" "select public.zz_upper_caller(jsonb_build_object('k', '$U1'))")]"
q "$DB" "drop function public.zz_upper_caller(jsonb)" > /dev/null
[ -z "$(err "$DB" "$R")" ] && [ "$(q "$DB" "select to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is null")" = t ] && [ -z "$(err "$DB" "$M")" ] && [ "$(fp "$DB")" = "$after" ] \
  || bad "after the uppercase caller: the helper was not dropped once the caller went, or the file did not apply again"
# a view and a SQL-standard (BEGIN ATOMIC) function that use zella_evidence_uuid without its name in any pg_proc.prosrc
# (CodeAnt on #728, thread 4841320238): the catalog records them in pg_depend (the view through its pg_rewrite rule).
# The rollback refuses before any change (ROLLBACK_DRIFT naming both), never part way through and never with a raw
# "cannot drop function" error: every function, the helper and the archive rows are as they were; once they go it runs
q "$DB" "create view public.zz_evidence_view as select public.zella_evidence_uuid('{}'::jsonb, 'k') as u; create function public.zz_atomic_caller(e jsonb) returns uuid language sql begin atomic select public.zella_evidence_uuid(e, 'k'); end" > /dev/null
planted=$(fp "$DB"); arch=$(q "$DB" "select count(*) || ':' || md5(string_agg(signature || definition_md5, ',' order by signature)) from public.zella_function_archive where migration = 'zella_consent_tie_opt_out'")
m1=$(msg "$DB" "$R")
case "$m1" in "ROLLBACK_DRIFT: "*zz_atomic_caller*zz_evidence_view*"Nothing was changed."*) dm=1;; *) dm=0;; esac
[ "$dm" = 1 ] && [ "$(fp "$DB")" = "$planted" ] \
  && [ "$(q "$DB" "select count(*) || ':' || md5(string_agg(signature || definition_md5, ',' order by signature)) from public.zella_function_archive where migration = 'zella_consent_tie_opt_out'")" = "$arch" ] \
  && [ "$(q "$DB" "select to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is not null and to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is not null")" = t ] \
  && ok "a view and a BEGIN ATOMIC function that use zella_evidence_uuid (pg_depend, not prosrc): the rollback refuses before any change (ROLLBACK_DRIFT naming both); functions, helper and archive rows unchanged" \
  || bad "pg_depend dependants of zella_evidence_uuid: rollback said [$m1]"
q "$DB" "drop view public.zz_evidence_view; drop function public.zz_atomic_caller(jsonb)" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not remove the planted view and BEGIN ATOMIC function"
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$before" ] && [ "$(acl "$DB" "$F3")" = "$before_acl" ] \
  && ok "the rollback, run twice, restores the structure the file found exactly" || bad "rollback not exact"
case "$(behavior "$DB" behavior.sql)" in *FAILED*) ok "after the rollback the finding is back";; *) bad "after rollback: $(behavior "$DB" behavior.sql)";; esac
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies again after the rollback" || bad "reapply"

# --- sql/zella_consent_tie_callbacks.sql after the messaging safety order (docs/admin/DEPLOY_ORDER.md steps 1 to 3)
blive "$DB2" > /dev/null && [ "$(err "$DB2" "$REPO/sql/zella_merge_ledger.sql")" = "" ] || { echo "FAIL build"; exit 1; }
for f in zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month; do
  [ "$(err "$DB2" "$REPO/sql/$f.sql")" = "" ] || bad "apply sql/$f.sql"
done
[ "$(msg "$DB2" "$MC")" = "VERSION_MISMATCH: apply sql/zella_contact_window.sql first" ] && ok "on live switches' zella_claim_callbacks it refuses, naming contact window" || bad "callbacks file before contact window: $(msg "$DB2" "$MC")"
[ "$(err "$DB2" "$REPO/sql/zella_contact_window.sql")" = "" ] || bad "apply sql/zella_contact_window.sql"
cbefore=$(fp "$DB2"); cacl=$(acl "$DB2" "$FC")
case "$(behavior "$DB2" callbacks.sql)" in *FAILED*) ok "the callbacks behavior fails on contact window's version";; *) bad "the callbacks behavior didn't fail without the file";; esac
[ "$(err "$DB2" "$MC")" = "" ] && ok "the callbacks file applies after contact window" || bad "callbacks apply: $(msg "$DB2" "$MC")"
cafter=$(fp "$DB2")
[ "$(err "$DB2" "$MC")" = "" ] && [ "$(fp "$DB2")" = "$cafter" ] && [ "$(acl "$DB2" "$FC")" = "$cacl" ] && ok "applies twice, changing nothing; grants and owner unchanged" || bad "callbacks second apply"
case "$(behavior "$DB2" callbacks.sql)" in "ALL PASSED") ok "callbacks behavior passes";; *) bad "callbacks behavior: $(behavior "$DB2" callbacks.sql)";; esac
[ "$(err "$DB2" "$REPO/sql/rollback/zella_contact_window_rollback.sql")" != "" ] && [ "$(fp "$DB2")" = "$cafter" ] \
  && ok "contact window's rollback refuses while this file is applied, changing nothing (roll this back first)" || bad "contact window rollback order"
def=$("${P[@]}" -d "$DB2" -c "select pg_get_functiondef($FC)")
q "$DB2" "do \$\$ begin execute regexp_replace(pg_get_functiondef($FC), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB2")
[ "$(err "$DB2" "$MC")" = "VERSION_MISMATCH" ] && [ "$(err "$DB2" "$RC")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB2")" = "$drift" ] \
  && ok "a changed zella_claim_callbacks stops the callbacks file and its rollback, changing nothing" || bad "callbacks drift"
printf '%s;\n' "$def" | "${P[@]}" -d "$DB2" -f - > /dev/null
[ "$(fp "$DB2")" = "$cafter" ] || bad "could not restore after the callbacks drift check"
q "$DB2" "create table public.zz_ctc as select * from public.zella_function_archive where migration = 'zella_consent_tie_callbacks'; delete from public.zella_function_archive where migration = 'zella_consent_tie_callbacks'" > /dev/null
d=$(fp "$DB2")
[ "$(err "$DB2" "$RC")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB2")" = "$d" ] && ok "the callbacks rollback refuses a missing archived original, changing nothing" || bad "callbacks missing archive"
q "$DB2" "insert into public.zella_function_archive select * from public.zz_ctc; drop table public.zz_ctc" > /dev/null
[ "$(err "$DB2" "$RC")" = "" ] && [ "$(err "$DB2" "$RC")" = "" ] && [ "$(fp "$DB2")" = "$cbefore" ] && [ "$(acl "$DB2" "$FC")" = "$cacl" ] \
  && ok "the callbacks rollback, run twice, restores contact window's version exactly" || bad "callbacks rollback not exact"
case "$(behavior "$DB2" callbacks.sql)" in *FAILED*) ok "after the callbacks rollback the finding is back";; *) bad "after callbacks rollback: $(behavior "$DB2" callbacks.sql)";; esac
[ "$(err "$DB2" "$MC")" = "" ] && [ "$(fp "$DB2")" = "$cafter" ] && ok "the callbacks file applies again" || bad "callbacks reapply"

# --- one rule (ARC-7): with all three D-247 files applied, every recorded_at ordering in a function that reads
# contact_consents puts an opt-out first at the same moment
for f in "$M" "$REPO/sql/zella_merge_keeps_opt_out.sql"; do [ "$(err "$DB2" "$f")" = "" ] || bad "apply $(basename "$f") on the messaging safety state"; done
# the rollback never drops zella_consent_latest while any function still calls it, whatever its hash (CodeAnt on
# #728, comment 4830232425): a merge changed by hand that still calls it, and any other function that calls it, make
# the rollback refuse (ROLLBACK_DRIFT, naming it), and nothing changes
H6="'public.zella_consent_latest(uuid,uuid,text,text,text,text)'::regprocedure"
state6="select md5(pg_get_functiondef($H6)) || md5(pg_get_functiondef('public.zella_can_contact(uuid,uuid,text,text)'::regprocedure)) || (select count(*) from public.zella_function_archive where migration = 'zella_consent_tie_opt_out')"
s6=$(q "$DB2" "$state6")
"${P[@]}" -d "$DB2" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure), 'AS \$function\$', 'AS \$function\$ /* changed by hand */'); end \$x\$" > /dev/null
o6=$("${P[@]}" -d "$DB2" -f "$R" 2>&1)
"${P[@]}" -d "$DB2" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure), 'AS \$function\$ /* changed by hand */', 'AS \$function\$'); end \$x\$" > /dev/null
"${P[@]}" -d "$DB2" -c "create function public.zt_uses_consent_latest() returns jsonb language sql as \$f\$ select to_jsonb(l) from public.zella_consent_latest(null, null, null, null, null, null) l limit 1 \$f\$" > /dev/null
o7=$("${P[@]}" -d "$DB2" -f "$R" 2>&1)
s7=$(q "$DB2" "$state6"); "${P[@]}" -d "$DB2" -c "drop function public.zt_uses_consent_latest()" > /dev/null
[[ "$o6" == *ROLLBACK_DRIFT*zella_merge_customers* ]] && [[ "$o7" == *ROLLBACK_DRIFT*zt_uses_consent_latest* ]] && [ "$s7" = "$s6" ] \
  && [ "$(q "$DB2" "select md5(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure))")" = 9b47e868a406369c17e50877fb7e96aa ] \
  && ok "the rollback refuses while any function still calls zella_consent_latest (a merge changed by hand, another function), and changes nothing" \
  || bad "rollback with a caller of zella_consent_latest left: [$(grep -m1 -E 'ERROR|ROLLBACK' <<< "$o6")] [$(grep -m1 -E 'ERROR|ROLLBACK' <<< "$o7")] [$s6] [$s7]"
# an applied file that redefines a function this file edits refuses to run again after it, never silently restoring the
# older lookup (CodeAnt on #728): sql/zella_unsubscribe_limit.sql (in sql/MANIFEST) checks zella_unsubscribe_email's
# version and refuses this file's, nothing changed. (The unguarded files before the schema baseline that also redefine
# them are never run again: docs/admin/DEPLOY_ORDER.md)
u0=$(q "$DB2" "select md5(pg_get_functiondef('public.zella_unsubscribe_email(text)'::regprocedure))")
ou=$("${P[@]}" -d "$DB2" -f "$REPO/sql/zella_unsubscribe_limit.sql" 2>&1)
[[ "$ou" == *VERSION_MISMATCH* ]] && [ "$(q "$DB2" "select md5(pg_get_functiondef('public.zella_unsubscribe_email(text)'::regprocedure))")" = "$u0" ] \
  && ok "sql/zella_unsubscribe_limit.sql run again after this file refuses (VERSION_MISMATCH); zella_unsubscribe_email keeps the tie rule" \
  || bad "unsubscribe_limit rerun: $(grep -m1 ERROR <<< "$ou" || echo applied)"
# any spelling of a call (both specialists on #728, B1): a space before the bracket, a quoted identifier, upper case and
# a real call on the line after a comment are all refused, and so is a name inside a string literal (format() or
# execute text: fail safe) (case-insensitive, whole word, on every function's source
# with its comments removed), and a BEGIN ATOMIC function that uses it (no source text; a dependency) makes the
# rollback refuse with ROLLBACK_DRIFT instead of a raw error. Each changes nothing
B1=(
  "zt_cl_space|create function public.zt_cl_space() returns bigint language sql as \$f\$ select count(*) from public.zella_consent_latest (null, null, null, null, null, null) \$f\$"
  "zt_cl_quoted|create function public.zt_cl_quoted() returns bigint language sql as \$f\$ select count(*) from public.\"zella_consent_latest\"(null, null, null, null, null, null) \$f\$"
  "zt_cl_upper|create function public.zt_cl_upper() returns bigint language sql as \$f\$ SELECT COUNT(*) FROM PUBLIC.ZELLA_CONSENT_LATEST(NULL, NULL, NULL, NULL, NULL, NULL) \$f\$"
  "zt_cl_after_comment|create function public.zt_cl_after_comment() returns bigint language plpgsql as \$f\$ begin -- a note first
  return (select count(*) from public.zella_consent_latest(null, null, null, null, null, null)); end \$f\$"
  "zt_cl_string|create function public.zt_cl_string() returns bigint language plpgsql as \$f\$ declare n bigint; begin execute format('select count(*) from public.%I(null, null, null, null, null, null)', 'zella_consent_latest') into n; return n; end \$f\$"
  "zt_cl_dashes_in_string|create function public.zt_cl_dashes_in_string() returns bigint language plpgsql as \$f\$ begin perform 'a--b'; return (select count(*) from public.zella_consent_latest(null, null, null, null, null, null)); end \$f\$"
  "zt_cl_open_in_string|create function public.zt_cl_open_in_string() returns bigint language plpgsql as \$f\$ begin perform '/*'; return (select count(*) from public.zella_consent_latest(null, null, null, null, null, null)); end /* */ \$f\$"
  "zt_cl_dollar_quote|create function public.zt_cl_dollar_quote() returns bigint language plpgsql as \$f\$ begin perform \$q\$--\$q\$; return (select count(*) from public.zella_consent_latest(null, null, null, null, null, null)); end \$f\$"
  "zt_cl_nested_comment|create function public.zt_cl_nested_comment() returns integer language sql as \$f\$ select 1 /* outer /* zella_consent_latest */ still a comment */ \$f\$"
  "zt_cl_atomic|create function public.zt_cl_atomic() returns bigint language sql begin atomic select count(*) from public.zella_consent_latest(null::uuid, null::uuid, null::text, null::text, null::text, null::text); end"
)
for c in "${B1[@]}"; do
  n=${c%%|*}; def=${c#*|}
  s8=$(q "$DB2" "$state6")
  "${P[@]}" -d "$DB2" -c "$def" > /dev/null || { bad "could not create $n"; continue; }
  o8=$("${P[@]}" -d "$DB2" -f "$R" 2>&1)
  s9=$(q "$DB2" "$state6")
  "${P[@]}" -d "$DB2" -c "drop function if exists public.$n()" > /dev/null 2>&1
  [[ "$o8" == *ROLLBACK_DRIFT*"$n"* ]] && [ "$s9" = "$s8" ] && ok "the rollback refuses while $n mentions or depends on zella_consent_latest (ROLLBACK_DRIFT), and changes nothing" \
    || bad "rollback with $n: [$(grep -m1 -E 'ERROR|ROLLBACK' <<< "$o8")] [$s8] [$s9]"
done
# any mention is refused, a comment included (both specialists on #728, NN-8: stripping comments let a marker inside a
# string hide a real call), except a function on the allow-list pinned by signature and source md5. On a copy with only
# the ledger and this file, a function that mentions the helper only in a comment makes the rollback refuse, changing
# nothing
DBC="${DB}_cm"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DBC" || exit 1
if bbase "$DBC" > /dev/null && [ "$(err "$DBC" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$DBC" "$M")" = "" ]; then
  "${P[@]}" -d "$DBC" -c "create function public.zt_cl_comment() returns integer language sql as \$f\$ select 1 /* zella_consent_latest is mentioned here */ \$f\$" > /dev/null
  sc=$(q "$DBC" "$state6"); oc=$("${P[@]}" -d "$DBC" -f "$R" 2>&1)
  [[ "$oc" == *ROLLBACK_DRIFT*zt_cl_comment* ]] && [ "$(q "$DBC" "$state6")" = "$sc" ] \
    && ok "a function not on the allow-list that mentions the helper only in a comment makes the rollback refuse, changing nothing" \
    || bad "comment-only mention: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$oc")"
else bad "copy for the comment-only case"; fi
dropmade "$DBC"
# with #726's form lead file applied (now on main), whose confirm trigger mentions the helper only in comments: this
# file's rollback runs without rolling #726 back first (NN-10), and #726's behavior still passes afterwards
DBF="${DB}_fl"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DBF" || exit 1
FL="$REPO/sql/zella_form_lead_match.sql"
if bbase "$DBF" > /dev/null && [ "$(err "$DBF" "$REPO/sql/zella_contact_key.sql")" = "" ] && [ "$(err "$DBF" "$REPO/sql/zella_merge_ledger.sql")" = "" ] \
   && [ "$(err "$DBF" "$FL")" = "" ] && [ "$(err "$DBF" "$M")" = "" ]; then
  # the released trigger (#726, on main) mentions the helper in comments only: its source md5 is the allow-listed one
  trg=$(q "$DBF" "select (p.prosrc ~* '\\mzella_consent_latest\\M') || ' ' || md5(p.prosrc) from pg_proc p where p.oid = 'public.zella_form_consent_confirm_trg()'::regprocedure")
  # a changed confirm trigger (another source md5) that still mentions the helper is not on the allow-list: refused
  "${P[@]}" -d "$DBF" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_form_consent_confirm_trg()'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$x\$" > /dev/null
  sf=$(q "$DBF" "$state6"); oc2=$("${P[@]}" -d "$DBF" -f "$R" 2>&1); sf2=$(q "$DBF" "$state6")
  "${P[@]}" -d "$DBF" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_form_consent_confirm_trg()'::regprocedure), 'AS \$function\$ ', 'AS \$function\$'); end \$x\$" > /dev/null
  [[ "$oc2" == *ROLLBACK_DRIFT*zella_form_consent_confirm_trg* ]] && [ "$sf2" = "$sf" ] \
    && ok "a changed confirm trigger (another source md5) that still mentions the helper makes the rollback refuse, changing nothing" \
    || bad "changed confirm trigger: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$oc2")"
  of=$("${P[@]}" -d "$DBF" -f "$R" 2>&1)
  fb=$("${P[@]}" -d "$DBF" -f "$REPO/tests/form_lead_match/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1)
  [ "$trg" = "true 4c8d64611f13d5965c9b3ecfd8a6bc47" ] && ! grep -q ERROR <<< "$of" && [ "$(q "$DBF" "select to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is null")" = t ] && [ "$fb" = "ALL PASSED" ] \
    && ok "with #726's form file applied (its confirm trigger mentions the helper only in comments, never calls it), this rollback runs without rolling #726 back, and #726's behavior still passes" \
    || bad "rollback with #726 applied: trigger [$trg] rollback [$(grep -m1 ERROR <<< "$of")] behavior [$fb]"
else bad "copy with #726's form file"; fi
dropmade "$DBF"
loose=$(q "$DB2" "select coalesce(string_agg(distinct p.proname, ' '), '') from pg_proc p, regexp_matches(pg_get_functiondef(p.oid), '(\\w+\\.)?recorded_at desc(,\\s*\\((\\w+\\.)?status = ''opted_out''\\) desc)?', 'g') m
  where p.pronamespace = 'public'::regnamespace and p.prosrc ilike '%contact_consents%' and m[2] is null")
[ -z "$loose" ] && ok "every latest-consent lookup orders an opt-out first at the same moment (zella_can_contact, the claim, unsubscribe, admin lookup, merge)" || bad "lookups without the tie rule: $loose"
# and none lets an opt-in dated in the future count early (owner ruling on #728, option c), nor an opt-in a merge
# brought in dated after that merge (option B): every function that picks a latest consent by recorded_at carries the
# whole rule at least as often as it orders by recorded_at desc
early=$(q "$DB2" "select coalesce(string_agg(p.proname, ' ' order by p.proname), '') from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.prosrc ilike '%contact_consents%'
    and (select count(*) from regexp_matches(pg_get_functiondef(p.oid), 'recorded_at desc', 'g'))
      > (select count(*) from regexp_matches(pg_get_functiondef(p.oid), 'status = ''opted_out'' or \\((\\w+\\.)?recorded_at <= clock_timestamp\\(\\) and not coalesce\\((\\w+\\.)?recorded_at > public\\.zella_merge_marker_time\\([a-z_.]+, (\\w+\\.)?evidence\\), false\\)\\)', 'g'))")
[ -z "$early" ] && ok "every latest-consent lookup carries the whole rule: a future-dated opt-in waits for its time, and one a merge brought in dated after it never counts" || bad "lookups without the whole rule: $early"
# and no function casts a reserved evidence key itself (the tenant specialist's probe on #728; NN-8, SEC-13): a bad
# value a member planted made every later consent write and read fail; they all read it through zella_evidence_time,
# which gives NULL for a bad value, never an error
cast=$(q "$DB2" "select coalesce(string_agg(p.proname, ' ' order by p.proname), '') from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.proname not in ('zella_evidence_time', 'zella_evidence_uuid', 'zella_merge_marker_time')
    and pg_get_functiondef(p.oid) ~ '->>\s*''(merged_at|merge_of|carried_by_merge|received_at|redirected_from_merged|merged_into)''\)?\s*::'")
[ -z "$cast" ] && ok "no function casts a reserved evidence or metadata key (merged_at, merged_into and the rest) itself; they read it through zella_evidence_time or zella_evidence_uuid" || bad "functions that cast a reserved evidence key: $cast"
[ "$(q "$DB2" "select bool_or(has_function_privilege(r, p, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.zella_evidence_time(jsonb,text)', 'public.zella_evidence_uuid(jsonb,text)', 'public.zella_merge_marker_time(uuid,jsonb)']) p")" = f ] \
  && ok "zella_evidence_time, zella_evidence_uuid and zella_merge_marker_time are callable by nobody (server only)" || bad "zella_evidence_time or zella_evidence_uuid grants"
# and on the messaging safety base with only this file and the merge file (backend review on #728; ruling on #728): every
# lookup carries the whole rule, zella_claim_callbacks included
DB3="${DB}_prod"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB3" || exit 1
dropmade "$DB3"
if bbase "$DB3" > /dev/null && [ "$(err "$DB3" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$DB3" "$M")" = "" ] && [ "$(err "$DB3" "$REPO/sql/zella_merge_keeps_opt_out.sql")" = "" ]; then
  early3=$(q "$DB3" "select coalesce(string_agg(p.proname, ' ' order by p.proname), '') from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prosrc ilike '%contact_consents%'
      and (select count(*) from regexp_matches(pg_get_functiondef(p.oid), 'recorded_at desc', 'g'))
        > (select count(*) from regexp_matches(pg_get_functiondef(p.oid), 'status = ''opted_out'' or \\((\\w+\\.)?recorded_at <= clock_timestamp\\(\\) and not coalesce\\((\\w+\\.)?recorded_at > public\\.zella_merge_marker_time\\([a-z_.]+, (\\w+\\.)?evidence\\), false\\)\\)', 'g'))")
  [ -z "$early3" ] && ok "on the messaging safety base with this file and the merge file, every latest-consent lookup carries the whole rule (zella_claim_callbacks included)" || bad "on the base, lookups without the whole rule: $early3"
else bad "base copy with the tie and merge files"; fi
dropmade "$DB3"
# and none mixes purposes (CodeAnt P1 on #728): every statement that picks a latest consent names the purpose it reads
mixed=$(q "$DB2" "select coalesce(string_agg(distinct p.proname, ' '), '') from pg_proc p
  cross join lateral regexp_matches(pg_get_functiondef(p.oid), '(from (?:public\\.)?contact_consents[^;]*?recorded_at desc)', 'g') as m(c)
  where p.pronamespace = 'public'::regnamespace and m.c[1] !~ 'purpose'")
[ -z "$mixed" ] && ok "no latest-consent lookup mixes purposes (every one names the purpose it reads)" || bad "lookups that mix purposes: $mixed"
for f in behavior.sql callbacks.sql; do case "$(behavior "$DB2" $f)" in "ALL PASSED") ;; *) bad "$f with every file: $(behavior "$DB2" $f)";; esac; done
"${P[@]}" -d "$DB2" -f "$REPO/tests/merge_keeps_opt_out/behavior.sql" 2>&1 | grep -q '^ALL PASSED$' && ok "with every file applied, the tie, callback and merge behaviors all pass" || bad "merge behavior with every file"
# zella_claim_callbacks and the deploy order (ruling on #728, CodeAnt 4835721674): the tie files go after live switches
# (#730) and contact window (#731), and give it the rule on contact window's version only (a02b3cdd -> 31f7d800). On
# production's and live switches' versions this file refuses, naming both, and changes nothing; so live switches and
# contact window are never stopped by it. In the order base, this file, the callbacks file (and the other way round)
# the function ends at 31f7d800, and the rollbacks in reverse order give contact window's version back exactly
CL="'public.zella_claim_callbacks(integer)'::regprocedure"; cl() { q "$1" "select md5(pg_get_functiondef($CL))"; }
DB4="${DB}_ord"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB4" || exit 1
fresh4() { dropmade "$DB4"; blive "$DB4" > /dev/null && [ "$(err "$DB4" "$REPO/sql/zella_merge_ledger.sql")" = "" ]; }
safety4() { local f; for f in zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month $1; do [ "$(err "$DB4" "$REPO/sql/$f.sql")" = "" ] || return 1; done; }
NAMED="VERSION_MISMATCH: apply sql/zella_live_switches.sql (#730), then sql/zella_contact_window.sql (#731) first (zella_claim_callbacks is production's or live switches' version)"
# production's version: refused, nothing changes; live switches and contact window then apply as on production
fresh4; o0=$(fp "$DB4")
[ "$(msg "$DB4" "$M")" = "$NAMED" ] && [ "$(fp "$DB4")" = "$o0" ] && [ "$(cl "$DB4")" = f461b104451734eb97ab673d9dcce9e0 ] && safety4 zella_contact_window \
  && [ "$(cl "$DB4")" = a02b3cdd66649320c5037a3447eddec9 ] \
  && ok "on production's zella_claim_callbacks this file refuses, naming live switches and contact window, changing nothing; both then apply" || bad "claim on production: $(cl "$DB4") $(msg "$DB4" "$M")"
# live switches alone: refused too, nothing changes; contact window then applies
fresh4
if safety4 ""; then
  o3=$(fp "$DB4")
  [ "$(msg "$DB4" "$M")" = "$NAMED" ] && [ "$(fp "$DB4")" = "$o3" ] && [ "$(err "$DB4" "$REPO/sql/zella_contact_window.sql")" = "" ] && [ "$(cl "$DB4")" = a02b3cdd66649320c5037a3447eddec9 ] \
    && ok "on live switches' zella_claim_callbacks this file refuses, naming both, changing nothing; contact window then applies" || bad "claim on live switches: $(msg "$DB4" "$M")"
else bad "live switches copy"; fi
# the base, then this file, then the callbacks file: 31f7d800; the callbacks file and its rollback change nothing; in
# reverse order (the callbacks rollback, this file's rollback) contact window's version comes back exactly; then the
# callbacks rollback runs again, twice, changing nothing (DB-2)
fresh4
if safety4 zella_contact_window; then
  o1=$(fp "$DB4")
  [ "$(err "$DB4" "$M")" = "" ] && [ "$(cl "$DB4")" = 31f7d8005535f2fdec7291af6dd30fe1 ] && o2=$(fp "$DB4") \
    && [ "$(err "$DB4" "$MC")" = "" ] && [ "$(fp "$DB4")" = "$o2" ] && [ "$(err "$DB4" "$RC")" = "" ] && [ "$(fp "$DB4")" = "$o2" ] \
    && [ "$(err "$DB4" "$R")" = "" ] && [ "$(fp "$DB4")" = "$o1" ] && [ "$(cl "$DB4")" = a02b3cdd66649320c5037a3447eddec9 ] \
    && ok "on the base this file gives zella_claim_callbacks the rule (31f7d800); the callbacks file and its rollback change nothing; this file's rollback restores contact window's version" \
    || bad "claim on the base: $(cl "$DB4") $(err "$DB4" "$MC") $(err "$DB4" "$RC")"
  [ "$(err "$DB4" "$RC")" = "" ] && [ "$(err "$DB4" "$RC")" = "" ] && [ "$(fp "$DB4")" = "$o1" ] \
    && ok "after that order the callbacks rollback runs again, twice, changing nothing (DB-2)" || bad "callbacks rollback again on the base: $(msg "$DB4" "$RC")"
else bad "messaging safety copy"; fi
# the other way round on the base: the callbacks file first, then this file: the same function (31f7d800); the rollbacks
# in reverse order (this file's, then the callbacks file's) give contact window's version back exactly
fresh4
if safety4 zella_contact_window; then
  o1=$(fp "$DB4")
  [ "$(err "$DB4" "$MC")" = "" ] && [ "$(err "$DB4" "$M")" = "" ] && [ "$(cl "$DB4")" = 31f7d8005535f2fdec7291af6dd30fe1 ] \
    && [ "$(err "$DB4" "$R")" = "" ] && [ "$(err "$DB4" "$RC")" = "" ] && [ "$(fp "$DB4")" = "$o1" ] && [ "$(cl "$DB4")" = a02b3cdd66649320c5037a3447eddec9 ] \
    && ok "on the base, the callbacks file then this file give the same zella_claim_callbacks (31f7d800), and the rollbacks in reverse order give contact window's version back" \
    || bad "callbacks file first: $(cl "$DB4") $(msg "$DB4" "$R") $(msg "$DB4" "$RC")"
else bad "messaging safety copy (callbacks file first)"; fi
# production's version with the rule added by hand (994dac91, what an earlier build of this file made): the callbacks
# file refuses it and changes nothing; no file makes it any more (CodeAnt 4835721674)
fresh4
q "$DB4" "do \$\$ begin execute replace(pg_get_functiondef('public.zella_claim_callbacks(integer)'::regprocedure), \$o\$order by k.recorded_at desc limit 1), false);\$o\$, \$n\$and k.purpose = 'transactional' and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))
                                order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1), false);   -- zella_consent_tie_callbacks (D-247; #728, c): an opt-out wins a tie, a future-dated opt-in waits for its time\$n\$); end \$\$" > /dev/null
o5=$(fp "$DB4")
[ "$(cl "$DB4")" = 994dac9122ca3eb7f73106a6595aeadd ] && [ "$(err "$DB4" "$MC")" = VERSION_MISMATCH ] && [ "$(err "$DB4" "$M")" = VERSION_MISMATCH ] && [ "$(fp "$DB4")" = "$o5" ] \
  && ok "production's version with the rule added by hand (994dac91) is refused by both tie files, changing nothing" || bad "994dac: $(cl "$DB4") $(msg "$DB4" "$MC") / $(msg "$DB4" "$M")"
dropmade "$DB4"
# sql/zella_merge_ledger.sql's unique key on customers (the backend specialist on #728; REL-1, SCL-4): an index the owner
# prebuilt CONCURRENTLY is taken over with no second build; an index under that name that isn't exactly the key stops
# the file (VERSION_MISMATCH); a lock it can't get within 2 seconds stops it (lock_timeout); each changes nothing.
# Without a prebuilt index it builds the key itself (every other copy here)
KL="$REPO/sql/zella_merge_ledger.sql"; KLR="$REPO/sql/rollback/zella_merge_ledger_rollback.sql"
KV="${DB}_lk"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$KV" || exit 1
dropmade "$KV"
if blive "$KV" > /dev/null; then
  "${P[@]}" -d "$KV" -c "create unique index concurrently customers_business_id_id_key on public.customers (business_id, id)" > /dev/null
  io=$(q "$KV" "select to_regclass('public.customers_business_id_id_key')::oid")
  [ "$(err "$KV" "$KL")" = "" ] && [ "$(q "$KV" "select conindid from pg_constraint where conrelid = 'public.customers'::regclass and conname = 'customers_business_id_id_key'")" = "$io" ] \
    && ok "a unique index the owner prebuilt CONCURRENTLY is taken over as the key, with no second build" || bad "prebuilt key index: $(err "$KV" "$KL")"
  [ "$(err "$KV" "$KLR")" = "" ] && [ -z "$(q "$KV" "select to_regclass('public.customers_business_id_id_key')")" ] && [ -z "$(q "$KV" "select to_regclass('public.zella_customer_merges')")" ] \
    && ok "the ledger file's rollback drops the key it took over and the ledger it made" || bad "ledger rollback after a prebuilt key: $(err "$KV" "$KLR")"
  "${P[@]}" -d "$KV" -c "create index customers_business_id_id_key on public.customers (business_id, id)" > /dev/null; kd=$(fp "$KV")
  [ "$(err "$KV" "$KL")" = "VERSION_MISMATCH" ] && [ "$(fp "$KV")" = "$kd" ] \
    && ok "an index under the key's name that isn't a valid unique (business_id, id) index stops the ledger file (VERSION_MISMATCH), changing nothing" || bad "wrong key index: $(err "$KV" "$KL")"
  "${P[@]}" -d "$KV" -c "drop index public.customers_business_id_id_key" > /dev/null; kd=$(fp "$KV")
  KAPP=zlk_k_$RID
  ( PGAPPNAME=$KAPP "${P[@]}" -d "$KV" -c "begin" -c "select count(*) from public.customers" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 ) & kh=$!
  kheld=$(held_on_customers "$KV" "$KAPP")
  ks=$(date +%s%N); ke=$("${P[@]}" -d "$KV" -f "$KL" 2>&1 | grep -m1 -o 'lock timeout'); kt=$(( ($(date +%s%N) - ks) / 1000000 ))
  kalive=0; kill -0 "$kh" 2> /dev/null && kalive=1
  # wait for that holder only: a bare wait would also wait for the name claim's session (a coprocess) and never return
  wait "$kh"
  [ "$kheld" = 1 ] && [ "$kalive" = 1 ] && [ "$ke" = "lock timeout" ] && [ "$kt" -le 3500 ] && [ "$(fp "$KV")" = "$kd" ] \
    && ok "while a session holds customers (seen in pg_locks first), the ledger file stops after its 2 second lock timeout ($kt ms), changing nothing" || bad "key lock timeout: held $kheld, holder alive $kalive, [$ke] ${kt} ms"
else bad "build of the key copy"; fi
dropmade "$KV"

# failures outside the checks (an unreadable fingerprint, a failed drop) are counted here too, as #292's finish() does
[ -s "$ZCLAIM_FAILS" ] && bad "$(wc -l < "$ZCLAIM_FAILS") failure(s) outside the checks: $(head -3 "$ZCLAIM_FAILS" | tr '\n' ' ')"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
