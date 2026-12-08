#!/usr/bin/env bash
# sql/zella_merge_keeps_opt_out.sql (owner decision D-247) on ISOLATED copies of production's database
# (tests/lib/build_live.sh) with sql/zella_consent_tie_opt_out.sql applied (it needs zella_consent_latest), never
# production (QA-1). Made up data (SEC-4). Checks: the behavior fails on production and
# passes after the file; read committed only; applies twice; grants and owner unchanged; drift stops the file and the
# rollback; the rollback refuses a missing archived original; the rollback is exact, twice; the finding is back; the
# file applies again.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/merge_keeps_opt_out"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
RID=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-8)   # run-unique default names
# ZTEST_DB names this run's databases. Leave it unset for a run-unique name. Two runs given the same ZTEST_DB at once:
# the second is refused before it builds anything (the whole-run name claim below; CodeAnt on #728,
# tests/merge_keeps_opt_out/blive_test.sh)
DB=${ZTEST_DB:-zmko_$RID}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zmko_tpl_$RID}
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
# every database this run makes is checked up front, before any is built: ZTEST_DB plus the longest suffix below must
# still be a name the isolation guard accepts (z + at most 40 characters), else the run stops here, never half way
# (CodeAnt on #728, as tests/security/run.sh does)
for sfx in _snd _mcm _cw _ec _er _cc _lt; do
  [[ "$DB$sfx" =~ ^z[a-z0-9_]{1,40}$ ]] \
    || { echo "REFUSED: '$DB$sfx' is not a test database name (z + at most 40 characters); use a ZTEST_DB of at most $((41 - 4)) characters" >&2; exit 1; }
done
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_merge_keeps_opt_out.sql"; R="$REPO/sql/rollback/zella_merge_keeps_opt_out_rollback.sql"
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
. "$REPO/tests/lib/messaging_safety_base.sh"
# every copy is built on the messaging safety base (live switches #730 and contact window #731 first; ruling on #728,
# CodeAnt 4835721674), unless "production" is given as the second argument
blive() { # db [production]: tests/lib/build_live.sh onto a name this run claimed, from its own template; the OID recorded either way
  local rc o
  if [ "$1" = "$DB" ]; then zclaim_build; rc=$?
  else
    [ -n "${CLAIMED[$1]:-}" ] || { echo "FAIL $1 is not a name this run claimed" >&2; return 1; }
    zclaim_check
    ZPG_TEMPLATE=$ZCLAIM_TPL "$REPO/tests/lib/build_live.sh" "$1"; rc=$?
    zclaim_record   # the template, when this build made it
    o=$(zclaim_oid "$1") && [[ "$o" =~ ^[0-9]+$ ]] && MADE[$1]=$o
  fi
  [ $rc = 0 ] && [ "${2:-}" != production ] && { zella_messaging_safety_base "$1" || rc=1; }
  return $rc
}
dropmade() { # db (a derived name): dropped only while it is the very database this run made (its recorded OID)
  zclaim_drop "$1" "${MADE[$1]:-}" 0; unset "MADE[$1]"; }
zclaim_on_exit() { # the derived names, after the claim's own cleanup of DB and the template (KEEP=1 keeps them)
  local d; [ "${KEEP:-}" = 1 ] && return 0
  for d in "${!CLAIMED[@]}"; do dropmade "$d"; done; }
zclaim_more $(for sfx in _snd _mcm _cw _ec _er _cc _lt; do echo "$DB$sfx"; done)
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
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
behavior() { "${P[@]}" -d "$1" -f "$HERE/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
F="'public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure"
# every existing function this file edits: grants, owner, security definer and settings must stay as they were
EDITED="'public.zella_merge_customers(uuid,uuid,uuid)', 'public.zella_unsubscribe_email(text)', 'public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)', 'public.zella_handle_inbound_sms_keyword(uuid,text,text)', 'public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)', 'public.zella_receive_inbound_email(text,jsonb)', 'public.zella_record_email_event(text,jsonb,text)', 'public.zella_move_open_work(uuid,uuid,uuid)', 'public.zella_offboard_member(uuid,uuid,uuid)', 'public.zella_recover_orphaned_work()', 'public.zella_rebalance_assignments()', 'public.zella_queue_lead_reactivation(integer)', 'public.zella_erase_customer(uuid,uuid)', 'public.zella_resolve_duplicate(uuid,text)'"
acl="select count(*) || ' ' || string_agg(p || '=' || coalesce(x.proacl::text, '') || ':' || x.proowner::regrole::text || ':' || x.prosecdef || ':' || coalesce(array_to_string(x.proconfig, ','), ''), ' ' order by p) from unnest(array[$EDITED]) p join pg_proc x on x.oid = p::regprocedure"
blive "$DB" > /dev/null && [ "$(err "$DB" "$REPO/sql/zella_merge_ledger.sql")" = "" ] || { echo "FAIL build"; exit 1; }
# it uses zella_consent_latest, from sql/zella_consent_tie_opt_out.sql: before that, it refuses and changes nothing
p0=$(fp "$DB")
[ "$("${P[@]}" -d "$DB" -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first (zella_consent_latest is missing)" ] \
  && [ "$(fp "$DB")" = "$p0" ] && ok "before sql/zella_consent_tie_opt_out.sql it refuses, naming that file, changing nothing" || bad "dependency guard"
[ "$(err "$DB" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] || { bad "apply sql/zella_consent_tie_opt_out.sql"; exit 1; }
before=$(fp "$DB"); before_acl=$(q "$DB" "$acl")
case "$(behavior "$DB")" in *FAILED*) ok "the behavior fails on the messaging safety base as it is, with the tie rule (a merge undoes an opt-out)";; *) bad "the behavior didn't fail without the file";; esac
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
# merges made before this file go into the merge ledger from their customer.merged audit records only (ruling on #728):
# one real merge in business A; a record naming another business's customer, and one with no valid merged_from, add
# nothing; a second run adds nothing (DB-2)
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0e5b0000-0000-0000-0000-0000000000a1', 'Backfill A', 'UTC', true, 'active'), ('0e5b0000-0000-0000-0000-0000000000a2', 'Backfill B', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, status) values ('0e5b0000-0000-0000-0000-000000000001', '0e5b0000-0000-0000-0000-0000000000a1', 'Kept', 'active'),
    ('0e5b0000-0000-0000-0000-000000000002', '0e5b0000-0000-0000-0000-0000000000a1', 'Dropped', 'archived'), ('0e5b0000-0000-0000-0000-000000000003', '0e5b0000-0000-0000-0000-0000000000a2', 'Other', 'active');
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data, created_at) values
    ('0e5b0000-0000-0000-0000-0000000000a1', 'customer.merged', 'customer', '0e5b0000-0000-0000-0000-000000000001', '{\"merged_from\": \"0e5b0000-0000-0000-0000-000000000002\"}', '2026-11-20 10:00:00+00'),
    ('0e5b0000-0000-0000-0000-0000000000a1', 'customer.merged', 'customer', '0e5b0000-0000-0000-0000-000000000001', '{\"merged_from\": \"0e5b0000-0000-0000-0000-000000000003\"}', '2026-11-21 10:00:00+00'),
    ('0e5b0000-0000-0000-0000-0000000000a1', 'customer.merged', 'customer', '0e5b0000-0000-0000-0000-000000000001', '{\"merged_from\": \"x\"}', '2026-11-22 10:00:00+00')" > /dev/null
# the dropped record as production's merge left it: archived, its metadata naming the kept record (merged_into)
q "$DB" "update public.customers set metadata = coalesce(metadata, '{}'::jsonb) || '{\"merged_into\": \"0e5b0000-0000-0000-0000-000000000001\"}' where id = '0e5b0000-0000-0000-0000-000000000002'" > /dev/null
# merges made by production's own merge before this file, one of whose dropped records a member later un-archived and
# gave a phone again (update_customer; the backend specialist's probe bf.sh on #728; NN-8): only a dropped record still
# archived, whose merged_into is the audit's kept record, goes into the ledger, so a do-not-text on the un-archived
# record stays on it and never reaches the kept customer
BF=0e5b0000-0000-0000-0000-0000000000b1; BO=0e5b0000-0000-0000-0000-0000000000e1
BK1=0e5b0000-0000-0000-0000-000000000011; BD1=0e5b0000-0000-0000-0000-000000000012; BK2=0e5b0000-0000-0000-0000-000000000021; BD2=0e5b0000-0000-0000-0000-000000000022
BAS="select set_config('request.jwt.claims', '{\"sub\": \"$BO\", \"role\": \"authenticated\", \"aal\": \"aal2\"}', true); set local role authenticated;"
"${P[@]}" -d "$DB" > /dev/null <<SQL || bad "legacy merge fixtures"
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$BF', 'Backfill legacy', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('$BO', 'owner@backfill.test', now());
insert into public.profiles (id) values ('$BO') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('$BF', '$BO', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values ('$BK1', '$BF', 'K1', '+15555559001'), ('$BD1', '$BF', 'D1', '+15555559002'),
  ('$BK2', '$BF', 'K2', '+15555559003'), ('$BD2', '$BF', 'D2', '+15555559004');
begin; $BAS select public.zella_merge_customers('$BF', '$BK1', '$BD1'); commit;
begin; $BAS select public.zella_merge_customers('$BF', '$BK2', '$BD2'); commit;
begin; $BAS select public.update_customer('$BF', '$BD2', p_status => 'active', p_phone => '+15555559004'); commit;
SQL
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply"
bf=$(q "$DB" "select coalesce(string_agg(business_id || ':' || dropped_id || '>' || kept_id || '@' || merged_at, ' '), '') from public.zella_customer_merges where business_id = '0e5b0000-0000-0000-0000-0000000000a1'")
[ "$bf" = "0e5b0000-0000-0000-0000-0000000000a1:0e5b0000-0000-0000-0000-000000000002>0e5b0000-0000-0000-0000-000000000001@2026-11-20 10:00:00+00" ] \
  && ok "the merge ledger is filled from the customer.merged audit records only (another business's customer and a bad id add nothing)" || bad "ledger backfill: [$bf]"
bl=$(q "$DB" "select coalesce(string_agg(right(dropped_id::text, 2) || '>' || right(kept_id::text, 2), ' ' order by dropped_id), '') from public.zella_customer_merges where business_id = '$BF'")
"${P[@]}" -d "$DB" > /dev/null 2>&1 <<SQL
begin; $BAS select public.zella_set_contact_preferences('$BF', '$BD2', null, true, null, null); commit;
SQL
[ "$bl" = "12>11" ] && [ "$(q "$DB" "select do_not_sms from public.customers where id = '$BD2'")" = t ] && [ "$(q "$DB" "select coalesce(do_not_sms, false) from public.customers where id = '$BK2'")" = f ] \
  && ok "a legacy merge whose dropped record was un-archived stays out of the ledger: a do-not-text on that record stays on it, never the kept customer" \
  || bad "legacy backfill with an un-archived record: ledger [$bl] D2 dnt=$(q "$DB" "select do_not_sms from public.customers where id = '$BD2'") K2 dnt=$(q "$DB" "select do_not_sms from public.customers where id = '$BK2'")"
# the customer key trigger decides "merged away" from the ledger only (backend review on #728): that un-archived record
# (its metadata still says merged_into) can be archived and un-archived again; a record the ledger holds as merged away
# still can't (CUSTOMER_MERGED), and its metadata keys stay
ar=$("${P[@]}" -d "$DB" 2>&1 <<SQL
begin; $BAS select public.update_customer('$BF', '$BD2', p_status => 'archived'); commit;
begin; $BAS select public.update_customer('$BF', '$BD2', p_status => 'active'); commit;
SQL
)
rd=$("${P[@]}" -d "$DB" 2>&1 <<SQL
begin; $BAS select public.update_customer('$BF', '$BD1', p_status => 'active'); commit;
SQL
)
! grep -q ERROR <<< "$ar" && [ "$(q "$DB" "select status || ':' || (metadata ? 'merged_into') from public.customers where id = '$BD2'")" = "active:true" ] \
  && grep -q "CUSTOMER_MERGED" <<< "$rd" && [ "$(q "$DB" "select status || ':' || (metadata ? 'merged_into') from public.customers where id = '$BD1'")" = "archived:true" ] \
  && ok "the key trigger follows the ledger: an un-archived record outside it can be archived and un-archived again; a ledger-merged record still can't (CUSTOMER_MERGED)" \
  || bad "key trigger and the ledger: archive/unarchive [$(grep -m1 ERROR <<< "$ar")] D2 $(q "$DB" "select status from public.customers where id = '$BD2'"); merged [$(grep -m1 ERROR <<< "$rd")]"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
[ "$(err "$DB" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(fp "$DB")" = "$after" ] \
  && ok "sql/zella_consent_tie_opt_out.sql runs again after this file (which edits its zella_unsubscribe_email) and changes nothing (DB-2)" || bad "tie file again after this file: $(err "$DB" "$REPO/sql/zella_consent_tie_opt_out.sql")"
[ "$(q "$DB" "select count(*) from public.zella_customer_merges where business_id = '0e5b0000-0000-0000-0000-0000000000a1'")" = 1 ] && ok "a second run adds nothing to the merge ledger" || bad "ledger backfill twice"
[ "$(q "$DB" "$acl")" = "$before_acl" ] && [ "${before_acl%% *}" = 14 ] && ok "grants, owner, security definer and settings of all 14 functions this file edits unchanged" \
  || bad "grants changed: $(diff <(tr ' ' '\n' <<< "$before_acl") <(tr ' ' '\n' <<< "$(q "$DB" "$acl")") | grep '^[<>]' | head -2)"
[ "$(q "$DB" "select bool_or(has_function_privilege(r, p, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.zella_consent_customer_guard()', 'public.zella_merged_flag_carry()', 'public.zella_customer_resolve_merged(uuid,uuid)', 'public.zella_customer_lock_final(uuid,uuid)', 'public.zella_customer_merged_away(uuid,uuid)', 'public.zella_customer_merge_keys()']) p")" = f ] \
  && ok "the consent write guard, the flag carry and the merge helpers are callable by nobody (server only)" || bad "trigger function grants"
# the customer-structure lock (backend review on #728): every function that writes more than one customer row in one
# transaction takes the business's merge lock in shared mode before its first customer write, and
# zella_resolve_duplicate takes it exclusive before it locks its review row
writers="'public.zella_record_email_event(text,jsonb,text)', 'public.zella_move_open_work(uuid,uuid,uuid)', 'public.zella_offboard_member(uuid,uuid,uuid)', 'public.zella_recover_orphaned_work()', 'public.zella_rebalance_assignments()', 'public.zella_queue_lead_reactivation(integer)'"
lockpos="position('pg_advisory_xact_lock_shared(pg_catalog.hashtextextended(''zella_merge|''' in d)"
# the first write of any kind, on any table (an insert, update or delete, or a performed function call)
firstwrite="regexp_instr(d, '(update|insert[[:space:]]+into|delete[[:space:]]+from)[[:space:]]+public[.]|perform[[:space:]]+public[.]', 1, 1, 0, 'i')"
missing=$(q "$DB" "select coalesce(string_agg(p, ', ' order by p), '') from unnest(array[$writers]) p, lateral (select pg_get_functiondef(p::regprocedure) d) x where not ($lockpos between 1 and $firstwrite) or position('public.zella_customer_merged_away(' in d) = 0")
ed=$(q "$DB" "select $lockpos between 1 and least(position('zella_approval_ok(' in d), $firstwrite) from (select pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure) d) x")
rd=$(q "$DB" "select position('pg_advisory_xact_lock(pg_catalog.hashtextextended(''zella_merge|''' in d) between 1 and position('from public.duplicate_reviews where id = p_review_id for update' in d) from (select pg_get_functiondef('public.zella_resolve_duplicate(uuid,text)'::regprocedure) d) x")
# and in every function that takes the business lock, shared or exclusive, it comes before the first row lock (FOR
# UPDATE, NO KEY UPDATE, SHARE or KEY SHARE), so none holds a customer while it waits for the lock (CodeAnt P1 on #728)
locked="$writers, 'public.zella_merge_customers(uuid,uuid,uuid)', 'public.zella_resolve_duplicate(uuid,text)', 'public.zella_erase_customer(uuid,uuid)'"
# every consent write that finds its customer by phone or email (CodeAnt P1 on #728): the business's customer-structure
# lock, shared, comes before it finds the customer (zella_match_customer, a phone or email lookup) and before any row
# lock, customer lock or write, so it waits for a merge in progress holding nothing
idw="'public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)', 'public.zella_handle_inbound_sms_keyword(uuid,text,text)', 'public.zella_receive_inbound_email(text,jsonb)', 'public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)'"
idfirst=$(q "$DB" "select coalesce(string_agg(p, ', ' order by p), '') from unnest(array[$idw]) p, lateral (select pg_get_functiondef(p::regprocedure) d) x,
  lateral (select position('pg_advisory_xact_lock_shared(pg_catalog.hashtextextended(''zella_merge|''' in d) lk,
                  regexp_instr(d, 'zella_match_customer\\(|zella_digits\\(phone\\) = v_digits|lower\\((c\\.)?email\\) = |zella_customer_lock_final\\(|insert[[:space:]]+into[[:space:]]+public[.]|update[[:space:]]+public[.]|[[:<:]]for[[:space:]]+(update|no[[:space:]]+key[[:space:]]+update|share|key[[:space:]]+share)[[:>:]]', 1, 1, 0, 'i') fw) y
  where y.lk = 0 or (y.fw > 0 and y.fw < y.lk)")
[ -z "$idfirst" ] && ok "every consent write that finds its customer by phone or email takes the customer-structure lock (shared) before it finds the customer and before any lock or write" \
  || bad "the customer-structure lock comes after a customer lookup, lock or write in: $idfirst"
rowfirst=$(q "$DB" "select coalesce(string_agg(p, ', ' order by p), '') from unnest(array[$locked]) p, lateral (select pg_get_functiondef(p::regprocedure) d) x,
  lateral (select regexp_instr(d, 'pg_advisory_xact_lock(_shared)?\\(pg_catalog\\.hashtextextended\\(''zella_merge\\|', 1, 1, 0, 'i') lk,
                  regexp_instr(d, '[[:<:]]for[[:space:]]+(update|no[[:space:]]+key[[:space:]]+update|share|key[[:space:]]+share)[[:>:]]', 1, 1, 0, 'i') rl) y
  where y.lk = 0 or (y.rl > 0 and y.rl < y.lk)")
[ -z "$rowfirst" ] && ok "in every function that takes the business lock, it comes before the first row lock" || bad "a row lock before the business lock in: $rowfirst"
[ -z "$missing" ] && [ "$rd" = t ] && [ "$ed" = t ] \
  && ok "every multi-row customer writer takes the customer-structure lock shared before its first write of any kind and skips merged-away records (zella_customer_merged_away); an erase takes it shared before its first write; resolving a duplicate takes it exclusive before its review row" \
  || bad "customer-structure lock missing in: [$missing] resolve_duplicate: $rd erase: $ed"
q "$DB" "alter table public.contact_consents disable trigger zella_consent_customer_guard" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses a disabled consent write guard (ROLLBACK_DRIFT), changing nothing" || bad "rollback with the guard disabled"
q "$DB" "alter table public.contact_consents enable trigger zella_consent_customer_guard" > /dev/null
[ "$(err "$DB" "$REPO/sql/rollback/zella_consent_tie_opt_out_rollback.sql")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$after" ] \
  && ok "the tie rule's rollback refuses while this file is applied (roll this back first), changing nothing" || bad "rollback order"
case "$(behavior "$DB")" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB")";; esac
# a changed zella_consent_latest (the reading the merge relies on) stops the file, changing nothing (CodeAnt P2 on #728)
CL="'public.zella_consent_latest(uuid,uuid,text,text,text,text)'::regprocedure"
cldef=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($CL)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($CL), 'select', 'select /* drift */', ''); end \$\$" > /dev/null
d=$(fp "$DB")
[ "$("${P[@]}" -d "$DB" -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: zella_consent_latest is not sql/zella_consent_tie_opt_out.sql's version" ] && [ "$(fp "$DB")" = "$d" ] \
  && ok "a changed zella_consent_latest stops the file (VERSION_MISMATCH), changing nothing" || bad "consent_latest drift: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep -m1 ERROR)"
printf '%s;\n' "$cldef" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore zella_consent_latest"
def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($F)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($F), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] \
  && ok "a changed zella_merge_customers stops the file (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drift"
printf '%s;\n' "$def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift check"
q "$DB" "create table public.zz_mko as select * from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out'; delete from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out'" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses a missing archived original (ROLLBACK_DRIFT), changing nothing" || bad "missing archive"
q "$DB" "insert into public.zella_function_archive select * from public.zz_mko; drop table public.zz_mko" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not undo the archive case"
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$before" ] && [ "$(q "$DB" "$acl")" = "$before_acl" ] \
  && ok "the rollback, run twice, restores the structure it found exactly" || bad "rollback not exact"
case "$(behavior "$DB")" in *FAILED*) ok "after the rollback the finding is back";; *) bad "after rollback: $(behavior "$DB")";; esac
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
# the documented rollback order (this file's, the callbacks file's, the tie file's; DEPLOY_ORDER), then this rollback
# again, twice: it changes nothing (DB-2, NN-10; backend review on #728). zella_unsubscribe_email is then production's
# version (90e42430) with no archive row of either file
TR="$REPO/sql/rollback/zella_consent_tie_opt_out_rollback.sql"; CR="$REPO/sql/rollback/zella_consent_tie_callbacks_rollback.sql"
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$CR")" = "" ] && [ "$(err "$DB" "$TR")" = "" ] && z1=$(fp "$DB") \
  && [ "$(q "$DB" "select md5(pg_get_functiondef('public.zella_unsubscribe_email(text)'::regprocedure))")" = 90e424307e1e33acfe9b83c478531325 ] \
  && [ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$z1" ] \
  && ok "after the documented rollback order, this rollback runs again, twice, and changes nothing" \
  || bad "rollback again after the documented order: $("${P[@]}" -d "$DB" -f "$R" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)"
# with main's sql/zella_inbound_email_sender.sql (built, it edits zella_receive_inbound_email's From parse): applied
# first, this file accepts its version and edits it; the rollback puts that version back exactly. The other way round,
# that file refuses (VERSION_MISMATCH), changing nothing, so it goes first (docs/admin/DEPLOY_ORDER.md)
IE="'public.zella_receive_inbound_email(text,jsonb)'::regprocedure"; SND="$REPO/sql/zella_inbound_email_sender.sql"
SD="${DB}_snd"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$SD" || exit 1
dropmade "$SD"
if blive "$SD" > /dev/null && [ "$(err "$SD" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$SD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ]; then
  [ "$(err "$SD" "$SND")" = "" ] || bad "apply sql/zella_inbound_email_sender.sql"
  s0=$(fp "$SD")
  [ "$(err "$SD" "$M")" = "" ] && [ "$(q "$SD" "select md5(pg_get_functiondef($IE))")" = dbadd571114e05e76bb6dcb08c351f0f ] && [ "$(err "$SD" "$M")" = "" ] \
    && [ "$(err "$SD" "$R")" = "" ] && [ "$(fp "$SD")" = "$s0" ] && [ "$(q "$SD" "select md5(pg_get_functiondef($IE))")" = 6a50df0218c690b415494d843fbacdcc ] \
    && ok "after sql/zella_inbound_email_sender.sql: applies (twice) on its version, and the rollback puts that version back exactly" || bad "with the sender file first"
  dropmade "$SD"
  if blive "$SD" > /dev/null && [ "$(err "$SD" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$SD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(err "$SD" "$M")" = "" ]; then
    s1=$(fp "$SD")
    [ "$(err "$SD" "$SND")" = "VERSION_MISMATCH" ] && [ "$(fp "$SD")" = "$s1" ] \
      && ok "the other way round, sql/zella_inbound_email_sender.sql refuses (VERSION_MISMATCH), changing nothing" || bad "sender file after this file: $(err "$SD" "$SND")"
  else bad "sender copy (this file first)"; fi
else bad "sender copy"; fi
dropmade "$SD"
# with #678's sql/zella_message_caller_match.sql (built, it edits zella_resolve_duplicate): applied first, this file
# accepts its version and edits it; the rollback puts that version back exactly. The other way round, that file refuses
# (VERSION_MISMATCH), changing nothing, so it goes first (docs/admin/DEPLOY_ORDER.md)
RDF="'public.zella_resolve_duplicate(uuid,text)'::regprocedure"; MCM="$REPO/sql/zella_message_caller_match.sql"
MD="${DB}_mcm"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$MD" || exit 1
dropmade "$MD"
if blive "$MD" > /dev/null && [ "$(err "$MD" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$MD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ]; then
  [ "$(err "$MD" "$MCM")" = "" ] || bad "apply sql/zella_message_caller_match.sql"
  m0=$(fp "$MD")
  [ "$(err "$MD" "$M")" = "" ] && [ "$(q "$MD" "select md5(pg_get_functiondef($RDF))")" = 28b330c6463828d23e237c28ce739145 ] && [ "$(err "$MD" "$M")" = "" ] \
    && [ "$(err "$MD" "$R")" = "" ] && [ "$(fp "$MD")" = "$m0" ] && [ "$(q "$MD" "select md5(pg_get_functiondef($RDF))")" = da85e9e8c0192121b255377403b98609 ] \
    && ok "after sql/zella_message_caller_match.sql (#678): applies (twice) on its zella_resolve_duplicate, and the rollback puts that version back exactly" || bad "with #678 first"
  dropmade "$MD"
  if blive "$MD" > /dev/null && [ "$(err "$MD" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$MD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(err "$MD" "$M")" = "" ]; then
    m1=$(fp "$MD")
    [ "$(err "$MD" "$MCM")" = "VERSION_MISMATCH" ] && [ "$(fp "$MD")" = "$m1" ] \
      && ok "the other way round, sql/zella_message_caller_match.sql refuses (VERSION_MISMATCH), changing nothing" || bad "#678 after this file: $(err "$MD" "$MCM")"
  else bad "#678 copy (this file first)"; fi
else bad "#678 copy"; fi
dropmade "$MD"
# with sql/zella_contact_window.sql (#731, in the messaging safety base; it edits zella_queue_lead_reactivation): this
# file accepts its version and edits it, and the rollback puts that version back exactly. The other way round can't be
# reached: on production's state the tie file this file needs refuses, naming live switches and contact window, so this
# file refuses too, changing nothing (ruling on #728, CodeAnt 4835721674)
QLR="'public.zella_queue_lead_reactivation(integer)'::regprocedure"
WD="${DB}_cw"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$WD" || exit 1
dropmade "$WD"
if blive "$WD" > /dev/null && [ "$(err "$WD" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$WD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ]; then
  w0=$(fp "$WD")
  [ "$(q "$WD" "select md5(pg_get_functiondef($QLR))")" = 055ed70e25443b1030e3546885cbbaef ] && [ "$(err "$WD" "$M")" = "" ] && [ "$(q "$WD" "select md5(pg_get_functiondef($QLR))")" = cee83c4c1587b4f3e1908af558bd3cc4 ] && [ "$(err "$WD" "$M")" = "" ] \
    && [ "$(err "$WD" "$R")" = "" ] && [ "$(fp "$WD")" = "$w0" ] && [ "$(q "$WD" "select md5(pg_get_functiondef($QLR))")" = 055ed70e25443b1030e3546885cbbaef ] \
    && ok "after sql/zella_contact_window.sql: applies (twice) on its zella_queue_lead_reactivation, and the rollback puts that version back exactly" || bad "with contact window first: $(err "$WD" "$M")"
  dropmade "$WD"
  if blive "$WD" production > /dev/null && [ "$(err "$WD" "$REPO/sql/zella_merge_ledger.sql")" = "" ]; then
    w1=$(fp "$WD")
    [ "$("${P[@]}" -d "$WD" -f "$REPO/sql/zella_consent_tie_opt_out.sql" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: apply sql/zella_live_switches.sql (#730), then sql/zella_contact_window.sql (#731) first (zella_claim_callbacks is production's or live switches' version)" ] \
      && [ "$(err "$WD" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$WD")" = "$w1" ] \
      && ok "on production's state the tie file refuses, naming live switches and contact window, and so does this file, changing nothing" || bad "on production's state: $(err "$WD" "$REPO/sql/zella_consent_tie_opt_out.sql") / $(err "$WD" "$M")"
  else bad "production copy"; fi
else bad "contact window copy"; fi
dropmade "$WD"
# main's erase chain (owner ruling on #728): the resolution note, notes cleanup, erasure hold, qualification and lost
# reason files, applied in their DEPLOY_ORDER order. On every state that chain can make, this file applies (twice) and
# its rollback puts that state's zella_erase_customer back exactly; each of the three chain files that apply on
# production's state refuses (VERSION_MISMATCH) after this file, changing nothing, so the chain goes first
EF="'public.zella_erase_customer(uuid,uuid)'::regprocedure"
CH=(zella_erase_customer_resolution_note zella_erased_notes_cleanup zella_customer_erasure_hold zella_erase_customer_qualification zella_erase_customer_lost_reason)
XD="${DB}_ec"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$XD" || exit 1
states=0; good=0; seen=""
for m in $(seq 0 31); do
  dropmade "$XD"
  blive "$XD" > /dev/null && [ "$(err "$XD" "$REPO/sql/zella_merge_ledger.sql")" = "" ] || { bad "erase chain copy"; break; }
  okc=1; for i in 0 1 2 3 4; do (( (m >> i) & 1 )) || continue; [ "$(err "$XD" "$REPO/sql/${CH[$i]}.sql")" = "" ] || { okc=0; break; }; done
  [ $okc = 1 ] || continue
  [ "$(err "$XD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] || { bad "tie file on erase chain state $m"; continue; }
  e0=$(q "$XD" "select md5(pg_get_functiondef($EF))"); states=$((states + 1)); seen="$seen $e0"
  x0=$(fp "$XD")
  [ "$(err "$XD" "$M")" = "" ] && [ "$(err "$XD" "$M")" = "" ] && [ "$(q "$XD" "select md5(pg_get_functiondef($EF))")" != "$e0" ] \
    && [ "$(err "$XD" "$R")" = "" ] && [ "$(fp "$XD")" = "$x0" ] && [ "$(q "$XD" "select md5(pg_get_functiondef($EF))")" = "$e0" ] && good=$((good + 1)) \
    || bad "erase chain state $m ($e0): $(err "$XD" "$M")"
done
nv=$(tr ' ' '\n' <<< "$seen" | sort -u | grep -c .)
[ "$good" = "$states" ] && [ "$nv" = 12 ] \
  && ok "on every state main's erase chain makes ($states states, $nv erase versions) this file applies twice, and the rollback puts that version back exactly" \
  || bad "erase chain: $good of $states states, $nv versions"
for f in zella_erase_customer_resolution_note zella_customer_erasure_hold zella_erase_customer_qualification; do
  dropmade "$XD"
  if blive "$XD" > /dev/null && [ "$(err "$XD" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$XD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(err "$XD" "$M")" = "" ]; then
    x1=$(fp "$XD"); e1=$(q "$XD" "select md5(pg_get_functiondef($EF))")
    [ "$(err "$XD" "$REPO/sql/$f.sql")" = "VERSION_MISMATCH" ] && [ "$(fp "$XD")" = "$x1" ] && [ "$(q "$XD" "select md5(pg_get_functiondef($EF))")" = "$e1" ] \
      && ok "sql/$f.sql applied after this file refuses (VERSION_MISMATCH), changing nothing" || bad "$f after this file: $(err "$XD" "$REPO/sql/$f.sql")"
  else bad "erase copy for $f"; fi
done
dropmade "$XD"
# an erase against a merge (owner ruling on #728): on a copy with the main erase chain's qualification and lost-reason
# files (production's erase can't erase), then the tie file and this file
ED="${DB}_er"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ED" || exit 1
dropmade "$ED"
if blive "$ED" > /dev/null && [ "$(err "$ED" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$ED" "$REPO/sql/zella_erase_customer_qualification.sql")" = "" ] \
   && [ "$(err "$ED" "$REPO/sql/zella_erase_customer_lost_reason.sql")" = "" ] && [ "$(err "$ED" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(err "$ED" "$M")" = "" ]; then
  while IFS= read -r line; do case "$line" in PASS*) ok "${line#PASS }";; *) bad "${line#FAIL }";; esac; done < <("$HERE/erase.sh" "$ED")
else bad "erase copy: $(err "$ED" "$M")"; fi
dropmade "$ED"
# two sessions at once (CodeAnt P1 on #728): on a fresh copy with the tie file and this file applied
CC="${DB}_cc"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$CC" || exit 1
dropmade "$CC"
if blive "$CC" > /dev/null && [ "$(err "$CC" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$CC" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(err "$CC" "$M")" = "" ]; then
  while IFS= read -r line; do case "$line" in PASS*) ok "${line#PASS }";; *) bad "${line#FAIL }";; esac; done < <("$HERE/concurrency.sh" "$CC")
else bad "concurrency copy"; fi
dropmade "$CC"

# the file creates triggers on customers, the voice path (AI-12, REL-1): while a session holds customers, it stops after
# its 2 second lock timeout, changing nothing
LV="${DB}_lt"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$LV" || exit 1
dropmade "$LV"
if blive "$LV" > /dev/null && [ "$(err "$LV" "$REPO/sql/zella_merge_ledger.sql")" = "" ] && [ "$(err "$LV" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ]; then
  ld=$(fp "$LV")
  LAPP=zlk_m_$RID
  ( PGAPPNAME=$LAPP "${P[@]}" -d "$LV" -c "begin" -c "lock table public.customers in row exclusive mode" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 ) & lh=$!
  lheld=$(held_on_customers "$LV" "$LAPP")
  l0=$(date +%s%N); lo=$("${P[@]}" -d "$LV" -f "$M" 2>&1); lt=$(( ($(date +%s%N) - l0) / 1000000 ))
  lalive=0; kill -0 "$lh" 2> /dev/null && lalive=1
  # wait for that holder only: a bare wait would also wait for the name claim's session (a coprocess) and never return
  wait "$lh"
  [ "$lheld" = 1 ] && [ "$lalive" = 1 ] && grep -q "lock timeout" <<< "$lo" && [ "$lt" -le 3500 ] && [ "$(fp "$LV")" = "$ld" ] \
    && ok "while a session holds customers (seen in pg_locks first), the file stops after its 2 second lock timeout ($lt ms), changing nothing" || bad "merge file lock timeout: held $lheld, holder alive $lalive, ${lt} ms $(grep -m1 ERROR <<< "$lo")"
else bad "build of the lock timeout copy"; fi
dropmade "$LV"
# failures outside the checks (an unreadable fingerprint, a failed drop) are counted here too, as #292's finish() does
[ -s "$ZCLAIM_FAILS" ] && bad "$(wc -l < "$ZCLAIM_FAILS") failure(s) outside the checks: $(head -3 "$ZCLAIM_FAILS" | tr '\n' ' ')"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
