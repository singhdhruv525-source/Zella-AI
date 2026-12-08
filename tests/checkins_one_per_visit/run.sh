#!/usr/bin/env bash
# sql/zella_checkins_one_per_visit.sql (D-104) on an isolated copy of production's schema before it (never production):
# the behavior checks fail without the file and pass with it (applied twice); two check-ins for one visit written at
# the same moment leave the second held back (it waits on the first's lock, seen in pg_locks); the apply and the
# rollback each wait at most 2 seconds for their lock on followup_tasks (a lock timeout after 2 to 4 seconds, behind a
# writer), a re-run never waits behind a reader, and the queued check-ins scan has a 2 second statement_timeout; the
# rollback (twice) restores the five
# functions, their grants and production's structure exactly; both files refuse a function that drifted, and a retry
# trigger that changed (also with the file's function absent); both refuse an archive that isn't production's version
# whole (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE_MISSING, VERSION_MISMATCH); the file refuses check-ins queued before it with no
# visit or beside another for their visit (CHECKINS_QUEUED); both refuse to run outside read committed and take the
# schema change lock; the rollback refuses an archive row under its name for another function; the file applies again
# after the rollback.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (handoff rule 8): run-unique names by default (ZPG_DB; the template ZPG_TEMPLATE), never the shared
# zlive. Both names are claimed for the whole run by the inline claim below, the template whether or not it exists (a
# second run with the same name refuses at once); a database that already exists is refused, never rebuilt; this run
# drops only what it made, each checked by the OID it recorded, and a failed drop fails the run. A template passed in
# ZPG_TEMPLATE that already exists is used, never dropped, and refused when it is stale, as build_live would drop and
# rebuild it (CodeAnt nitpick on #285; tests/checkins_one_per_visit/claim_test.sh).
ZSFX="$$_$RANDOM"; DB=${ZPG_DB:-zpr_checkins_$ZSFX}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpr_checkins_tpl_$ZSFX}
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
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
# a passed-in template that exists is used, never rebuilt: build_live drops and rebuilds a template whose fingerprint
# (its comment: the md5 of the baseline, sql/MANIFEST and every file it lists, as build_live computes it) is not the
# current inputs', so a stale one is refused here, before any build, and left as it is (as #292)
if [ "$ZCLAIM_TPL_NEW" = 0 ]; then
  ZIN=("$REPO"/sql/baseline/*.sql "$REPO/sql/MANIFEST")
  while read -r f; do ZIN+=("$REPO/sql/$f.sql"); done < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$')
  want=$(cat "${ZIN[@]}" | md5sum | cut -c1-12) || { echo "REFUSED: could not compute the build inputs' fingerprint"; exit 1; }
  have=$(zclaim_psql -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$ZPG_TEMPLATE'") \
    || { echo "REFUSED: could not read the template's fingerprint; nothing was dropped or made"; exit 1; }
  [ "$have" = "$want" ] || { echo "REFUSED: the template $ZPG_TEMPLATE is stale (fingerprint '$have', the inputs are $want); build_live would rebuild it, so it is left as it is (set ZPG_TEMPLATE to a new name)"; exit 1; }
fi
zclaim_build --until zella_checkins_one_per_visit || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (CodeAnt nitpick on #740)
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_checkins_one_per_visit.sql"; RB="$REPO/sql/rollback/zella_checkins_one_per_visit_rollback.sql"
T="$HERE/behavior.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
SIGS="'public.zella_set_message_policy(uuid,jsonb)'::regprocedure, 'public.zella_message_policy_for(uuid)'::regprocedure, 'public.zella_message_policy_trg()'::regprocedure, 'public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)'::regprocedure, 'public.zella_decide_draft(uuid,boolean,text)'::regprocedure"
fns() { "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text) from pg_proc where oid in ($SIGS)"; }
TRG="'public.zella_message_policy_trg()'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($TRG), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($TRG)"; }

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks passed without the migration"; exit 1; fi
echo "PASS the behavior checks fail without the migration (an owner can still choose a check-in after every visit)"
before=$(fp); before_fns=$(fns)
if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1); then echo "FAIL the file ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = "$before_fns" ] || { echo "FAIL expected ISOLATION_REQUIRED and no change, got: $out"; exit 1; }
# the apply waits at most 2 seconds for its lock on followup_tasks (backend review of #285: appointment triggers write
# it for the AI receptionist's bookings, AI-12): while another session holds a write lock on it, the apply stops with a
# lock timeout, and changes nothing. The holder is synchronized on the lock itself, never on timing: it answers only
# once its LOCK TABLE has returned, and pg_locks (after pg_stat_clear_snapshot(), by its run-unique application name)
# shows the lock granted; it holds it until this check ends. The wait is bounded by what lock_timeout = 2s guarantees
# (as the other voice path files; AI-12's budget, backend review of #285), 2 to 4 seconds (CodeAnt nitpick on #285:
# "at most 15" let a longer timeout pass); a file with no timeout would wait for the holder, so the apply is stopped at
# 30 seconds and that fails too. The rollback is held to the same bound (AI-12; tenant and backend reviews of #285): its
# DROP TRIGGER on followup_tasks waits at most 2 seconds too, checked below once the file is on, and a re-run of the
# file never waits behind a reader (CREATE OR REPLACE TRIGGER, share row exclusive, never access exclusive).
HOLDAPP="zr_checkin_hold_$ZSFX"
hold() {   # $1 the lock mode (default row exclusive, a writer; access share is a reader), $2 its pg_locks name: a session
           # holding it on followup_tasks, seen granted in pg_locks; it answers only once it holds it
  local mode=${1:-row exclusive} name=${2:-RowExclusiveLock}
  HOLDERR=$(mktemp)
  coproc HOLD { PGAPPNAME=$HOLDAPP exec "${P[@]}" 2> "$HOLDERR"; }
  HOLD_IN=${HOLD[1]}; HOLD_OUT=${HOLD[0]}; HOLD_PID_=$HOLD_PID
  echo "begin; lock table public.followup_tasks in $mode mode; select 'held';" >&"$HOLD_IN"
  local got="" held; read -r -t 30 got <&"$HOLD_OUT" || true
  held=$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
    where a.datname = current_database() and a.application_name = '$HOLDAPP' and l.locktype = 'relation'
      and l.relation = 'public.followup_tasks'::regclass and l.mode = '$name' and l.granted" | tail -1)
  [ "$got" = held ] && [ "$held" = 1 ] || { echo "FAIL the session holding followup_tasks never held it ('$got', $held): $(head -3 "$HOLDERR")"; kill "$HOLD_PID_" 2> /dev/null || true; exit 1; }; }
release() { echo "rollback;" >&"$HOLD_IN"; exec {HOLD_IN}>&-; wait "$HOLD_PID_" || true; rm -f "$HOLDERR"; }
blocked() {   # $1 what, then the command: run while the lock is held; sets out, arc and took (ms)
  local what=$1; shift; hold; t0=$(date +%s%N); arc=0
  out=$(timeout 30 "$@" 2>&1) || arc=$?
  took=$(( ($(date +%s%N) - t0) / 1000000 )); release
  [ "$arc" != 0 ] || { echo "FAIL $what ran while another session held a write lock on followup_tasks"; exit 1; }; }
blocked "the file" "${P[@]}" -f "$F"
[[ "$out" == *"canceling statement due to lock timeout"* ]] && [ "$took" -ge 2000 ] && [ "$took" -le 4000 ] && [ "$(fns)" = "$before_fns" ] \
  || { echo "FAIL expected a lock timeout after 2 to 4 seconds (lock_timeout = 2s) and nothing changed, got (exit $arc, $took ms): $out"; exit 1; }
echo "PASS the apply waits at most 2 seconds for its lock on followup_tasks (lock timeout after $took ms, within 2 to 4 s), changing nothing"
"${P[@]}" -f "$F" > /dev/null; after_fns=$(fns); "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] && [ "$after_fns" != "$before_fns" ] || { echo "FAIL the first apply changed nothing or a second apply changed the functions"; exit 1; }
echo "PASS refuses outside read committed; applies, and a second run changes nothing"
# the rollback, with the file on, while another session holds a write lock on followup_tasks: its DROP TRIGGER waits at
# most 2 seconds (lock_timeout), then it stops and changes nothing: the five functions and the retry trigger stay
trg() { "${P[@]}" -c "select count(*) from pg_trigger where tgrelid = 'public.followup_tasks'::regclass and tgname = 'zella_checkin_retry'"; }
blocked "the rollback" "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[[ "$out" == *"canceling statement due to lock timeout"* ]] && [ "$took" -ge 2000 ] && [ "$took" -le 4000 ] && [ "$(fns)" = "$after_fns" ] && [ "$(trg)" = 1 ] \
  || { echo "FAIL expected the rollback to stop with a lock timeout after 2 to 4 seconds and nothing changed, got (exit $arc, $took ms, trigger $(trg)): $out"; exit 1; }
echo "PASS the rollback waits at most 2 seconds for its lock on followup_tasks (lock timeout after $took ms, within 2 to 4 s), changing nothing"
# a re-run of the file, with the file on, while another session reads followup_tasks (access share): it never waits
# behind a reader (backend review of #285: DROP TRIGGER and CREATE TRIGGER took access exclusive, which waits for
# every reader and then blocks every booking's write behind it; CREATE OR REPLACE TRIGGER takes share row exclusive)
hold "access share" AccessShareLock; t0=$(date +%s%N); arc=0
out=$(timeout 30 "${P[@]}" -f "$F" 2>&1) || arc=$?
took=$(( ($(date +%s%N) - t0) / 1000000 )); release
[ "$arc" = 0 ] && [ "$(fns)" = "$after_fns" ] && [ "$(trg)" = 1 ] \
  || { echo "FAIL a re-run of the file waited behind a reader of followup_tasks (exit $arc, $took ms): $out"; exit 1; }
echo "PASS a re-run of the file never waits behind a reader of followup_tasks ($took ms), and changes nothing"
# the CHECKINS_QUEUED scan runs while writes to followup_tasks are blocked, so it has a time limit of its own (backend
# review of #285): the file sets a short statement_timeout right before it and puts it back right after
grep -Pzoq "set local statement_timeout = '2s';\ndo \\\$\\\$ begin\n  if coalesce\(current_setting\('zella_checkins_one_per_visit.changed'" "$F" \
  && grep -q "^set local statement_timeout to default;" "$F" \
  || { echo "FAIL the CHECKINS_QUEUED scan has no statement_timeout of its own"; exit 1; }
echo "PASS the CHECKINS_QUEUED scan, run while writes wait, stops after 2 seconds (statement_timeout)"
"${P[@]}" -f "$T" | grep -o 'PASS .*'
# two check-ins for one visit written at the same moment by two sessions: the second waits for the first and is held
# back (DB-8: a lock per customer, never a bare check then insert). Its own fake business, removed afterwards.
"${P[@]}" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status)
    values ('c2000000-0000-0000-0000-000000000010', 'Check-ins race', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone)
    values ('c2000000-0000-0000-0000-000000000011', 'c2000000-0000-0000-0000-000000000010', 'Bo', '+15555550102');
  insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status)
    values ('c2000000-0000-0000-0000-000000000012', 'c2000000-0000-0000-0000-000000000010', 'c2000000-0000-0000-0000-000000000011',
            'Visit', now() - interval '2 hours', now() - interval '1 hour', 'completed')" > /dev/null
checkin() { # id, kind
  echo "insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at)
    values ('$1', 'c2000000-0000-0000-0000-000000000010', 'c2000000-0000-0000-0000-000000000011',
            'c2000000-0000-0000-0000-000000000012', '$2', 'sms', now());"; }
# run-unique application names, every look limited to this run's database, and the activity snapshot cleared before
# each look, so two runs at once never see each other's sessions. Synchronized on the lock itself, never on timing, and
# with no sleeps (backend review of #285): session 1 is a psql session that answers only after its check-in's insert
# has returned, so it holds the customer lock (pg_locks shows its advisory lock granted); session 2 then writes its
# check-in, and session 1 commits only once pg_locks shows session 2 waiting for an advisory lock it can't get (the
# customer lock), seen within 10 seconds or RACE_TIMEOUT and the check fails.
S1APP="zr_checkin_s1_$ZSFX"; S2APP="zr_checkin_s2_$ZSFX"; S1ERR=$(mktemp)
waiting() { # $1 application name, $2 granted (t/f): that run-unique session's advisory locks in that state
  "${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
    where a.datname = current_database() and a.application_name = '$1' and l.locktype = 'advisory' and l.granted = $2" | tail -1; }
coproc S1 { PGAPPNAME=$S1APP exec "${P[@]}" 2> "$S1ERR"; }
S1_IN=${S1[1]}; S1_OUT=${S1[0]}; S1_PID_=$S1_PID
{ echo "begin;"; checkin c2000000-0000-0000-0000-000000000031 feedback_request; echo "select 'inserted';"; } >&"$S1_IN"
got=""; read -r -t 30 got <&"$S1_OUT" || true
[ "$got" = inserted ] && [ "$(waiting "$S1APP" true)" -ge 1 ] \
  || { echo "FAIL session 1's check-in did not hold the customer lock ('$got'): $(head -3 "$S1ERR")"; kill "$S1_PID_" 2> /dev/null || true; exit 1; }
checkin c2000000-0000-0000-0000-000000000032 post_appointment_follow_up | PGAPPNAME=$S2APP "${P[@]}" -f - > /dev/null &
second=$!
echo "do \$\$ declare t timestamptz := clock_timestamp() + interval '10 seconds'; begin
        loop
          perform pg_stat_clear_snapshot();
          exit when exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                             where a.datname = current_database() and a.application_name = '$S2APP' and l.locktype = 'advisory' and not l.granted);
          if clock_timestamp() > t then raise exception 'RACE_TIMEOUT: session 2 never waited on the customer lock'; end if;
        end loop; end \$\$;
      select 'seen';" >&"$S1_IN"
got=""; read -r -t 30 got <&"$S1_OUT" || true
if [ "$got" = seen ]; then echo "commit; select 'committed';" >&"$S1_IN"; read -r -t 30 got <&"$S1_OUT" || true; fi
exec {S1_IN}>&-; wait "$S1_PID_" || true; wait "$second" || true
s1err=$(cat "$S1ERR"); rm -f "$S1ERR"
[ "$got" = committed ] || { echo "FAIL session 1 never saw session 2 wait on the lock (pg_locks): $s1err"; exit 1; }
got=$("${P[@]}" -c "select string_agg(kind || '=' || status, ',' order by id) from public.followup_tasks where business_id = 'c2000000-0000-0000-0000-000000000010'
  and kind in ('feedback_request', 'post_appointment_follow_up')")
"${P[@]}" -c "delete from public.followup_tasks where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.appointments where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.customers where business_id = 'c2000000-0000-0000-0000-000000000010';
  delete from public.businesses where id = 'c2000000-0000-0000-0000-000000000010'" > /dev/null
[ "$got" = "feedback_request=pending,post_appointment_follow_up=skipped" ] \
  || { echo "FAIL two check-ins for one visit at the same moment: expected the second held back, got $got"; exit 1; }
echo "PASS two check-ins for one visit at the same moment: the second waits for the first's lock (seen in pg_locks) and is held back"
rollback > /dev/null; rollback > /dev/null
[ "$(fns)" = "$before_fns" ] || { echo "FAIL the rollback did not restore the five functions and their grants exactly"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks still pass after the rollback"; exit 1; fi
echo "PASS rollback twice restores the five functions, their grants and production's structure exactly"
def=$(saved); drift
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$F" > /dev/null; def=$(saved); drift
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] || { echo "FAIL expected ROLLBACK_DRIFT, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) both refuse a function that drifted"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
"${P[@]}" -f "$T" > /dev/null
echo "PASS applies again after the rollback, and the behavior checks pass again"
# the retry trigger itself drifted (CodeAnt P2 on #285): another WHEN, or switched off, with the same function body.
# The migration refuses (VERSION_MISMATCH) and the rollback refuses (ROLLBACK_DRIFT), and neither changes the trigger.
tdef() { "${P[@]}" -c "select coalesce((select pg_get_triggerdef(t.oid) || '|' || t.tgenabled::text from pg_trigger t
  where t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'), 'none')"; }
mine=$(tdef)
for change in "drop trigger zella_checkin_retry on public.followup_tasks; create trigger zella_checkin_retry before update of status on public.followup_tasks for each row when (old.status = 'failed') execute function public.zella_checkin_retry_trg()" \
              "alter table public.followup_tasks disable trigger zella_checkin_retry"; do
  "${P[@]}" -c "$change" > /dev/null; changed=$(tdef)
  if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration replaced a changed retry trigger"; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(tdef)" = "$changed" ] || { echo "FAIL expected VERSION_MISMATCH and the trigger kept, got: $out"; exit 1; }
  if out=$(rollback 2>&1); then echo "FAIL the rollback dropped a changed retry trigger"; exit 1; fi
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(tdef)" = "$changed" ] && [ "$(fns)" = "$after_fns" ] || { echo "FAIL expected ROLLBACK_DRIFT and nothing changed, got: $out"; exit 1; }
  "${P[@]}" -c "drop trigger zella_checkin_retry on public.followup_tasks; create trigger zella_checkin_retry before update of status on public.followup_tasks
    for each row when (old.status = 'failed' and new.status = 'pending') execute function public.zella_checkin_retry_trg()" > /dev/null
  [ "$(tdef)" = "$mine" ] || { echo "FAIL could not put the retry trigger back: $(tdef)"; exit 1; }
done
"${P[@]}" -f "$F" > /dev/null; [ "$(tdef)" = "$mine" ] || { echo "FAIL the file changed its own retry trigger on a second run"; exit 1; }
echo "PASS the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) both refuse a retry trigger that changed, and keep it"
LOCK="hashtextextended('zella_schema_change', 0)"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
done
if out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback 2>&1); then echo "FAIL the rollback ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL expected ISOLATION_REQUIRED from the rollback, got: $out"; exit 1; }
echo "PASS the migration and the rollback take the schema change lock and refuse outside read committed"
# the archive pairing (the rollback hardening, as #291's and #740's): the rollback runs an archived function only when
# its stored md5 and the md5 of its text are both production's; a missing archive row is ROLLBACK_ARCHIVE_MISSING; a
# re-run of the file checks the same pair. Nothing changes.
AW="where migration = 'zella_checkins_one_per_visit' and signature = 'public.zella_decide_draft(uuid,boolean,text)'"
arch() { "${P[@]}" -c "select coalesce(string_agg(signature || ':' || definition_md5 || ':' || md5(definition), ',' order by signature), '-') from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'"; }
arch0=$(arch)
for step in "update public.zella_function_archive set definition_md5 = md5('x') $AW~ROLLBACK_DRIFT~a stored md5 that isn't production's" \
            "update public.zella_function_archive set definition_md5 = '7b92fc3ca810755ab48ffe626cbaf2e2', definition = definition || ' ' $AW~ROLLBACK_DRIFT~an archived text that isn't production's" \
            "delete from public.zella_function_archive $AW~ROLLBACK_ARCHIVE_MISSING~no archive row"; do
  "${P[@]}" -c "create table if not exists public.zr_arch as select * from public.zella_function_archive $AW" > /dev/null
  "${P[@]}" -c "${step%%~*}" > /dev/null; a1=$(arch); want=${step#*~}; want=${want%%~*}
  if out=$(rollback 2>&1); then echo "FAIL the rollback ran with ${step##*~}"; exit 1; fi
  [[ "$out" == *"$want"* ]] && [ "$(fns)" = "$after_fns" ] && [ "$(arch)" = "$a1" ] && [ "$(tdef)" = "$mine" ] || { echo "FAIL expected $want and nothing changed (${step##*~}), got: $out"; exit 1; }
  if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL a re-run passed with ${step##*~}"; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fns)" = "$after_fns" ] && [ "$(arch)" = "$a1" ] || { echo "FAIL expected VERSION_MISMATCH from a re-run (${step##*~}), got: $out"; exit 1; }
  "${P[@]}" -c "delete from public.zella_function_archive $AW; insert into public.zella_function_archive select * from public.zr_arch; drop table public.zr_arch" > /dev/null
  [ "$(arch)" = "$arch0" ] || { echo "FAIL could not put the archive row back: $(arch) / $arch0"; exit 1; }
done
echo "PASS the rollback (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE_MISSING) and a re-run (VERSION_MISMATCH) refuse an archive that isn't production's version whole, and change nothing"
# an archive row under this file's name for another function (backend review of #285): the rollback runs and deletes only
# the five rows it checked, so it refuses (ROLLBACK_DRIFT), runs nothing and keeps that row
"${P[@]}" -c "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  select 'zella_checkins_one_per_visit', 'public.zr_other()', d, md5(d) from (select \$d\$create or replace function public.zr_other() returns int language sql as 'select 1'\$d\$ as d) x" > /dev/null
a1=$(arch)
if out=$(rollback 2>&1); then echo "FAIL the rollback ran with another function's archive row under its name"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = "$after_fns" ] && [ "$(arch)" = "$a1" ] && [ -z "$("${P[@]}" -c "select to_regprocedure('public.zr_other()')")" ] \
  || { echo "FAIL expected ROLLBACK_DRIFT, nothing run and the row kept, got: $out / $(arch)"; exit 1; }
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_checkins_one_per_visit' and signature = 'public.zr_other()'; drop function if exists public.zr_other()" > /dev/null
[ "$(arch)" = "$arch0" ] || { echo "FAIL could not remove the other archive row"; exit 1; }
echo "PASS the rollback refuses an archive row under its name for another function (ROLLBACK_DRIFT): it runs nothing and keeps the row"

# rolled back: a trigger named zella_checkin_retry that isn't this file's, with this file's function absent (CodeAnt P2
# on #285): the migration refuses (VERSION_MISMATCH) and the rollback refuses (ROLLBACK_DRIFT); neither replaces or
# drops it
rollback > /dev/null
[ "$(fns)" = "$before_fns" ] && [ "$(tdef)" = none ] || { echo "FAIL the rollback before the trigger case"; exit 1; }
"${P[@]}" -c "create function public.zr_other_trg() returns trigger language plpgsql as \$f\$ begin return new; end \$f\$;
  create trigger zella_checkin_retry before update of status on public.followup_tasks for each row execute function public.zr_other_trg()" > /dev/null
other=$(tdef)
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration replaced another function's zella_checkin_retry trigger"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(tdef)" = "$other" ] && [ "$(fns)" = "$before_fns" ] || { echo "FAIL expected VERSION_MISMATCH and the trigger kept, got: $out"; exit 1; }
if out=$(rollback 2>&1); then echo "FAIL the rollback dropped another function's zella_checkin_retry trigger"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(tdef)" = "$other" ] || { echo "FAIL expected ROLLBACK_DRIFT and the trigger kept, got: $out"; exit 1; }
"${P[@]}" -c "drop trigger zella_checkin_retry on public.followup_tasks; drop function public.zr_other_trg()" > /dev/null
echo "PASS with this file's function absent, a zella_checkin_retry trigger that isn't this file's stops the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), and is kept"

# check-ins queued before the file (CodeAnt P2 on #285): one pending with no visit (as an industry automation queued
# them before), or pending beside another check-in for its visit, stops the file (CHECKINS_QUEUED), changing nothing;
# with none, it applies; a re-run never waits for one queued after it
"${P[@]}" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status)
    values ('c3000000-0000-0000-0000-000000000010', 'Check-ins queued', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone)
    values ('c3000000-0000-0000-0000-000000000011', 'c3000000-0000-0000-0000-000000000010', 'Gus', '+15555550107');
  insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status)
    values ('c3000000-0000-0000-0000-000000000012', 'c3000000-0000-0000-0000-000000000010', 'c3000000-0000-0000-0000-000000000011',
            'Visit', now() - interval '5 days', now() - interval '5 days' + interval '1 hour', 'completed')" > /dev/null
q3() { "${P[@]}" -c "$1" > /dev/null; }
task3() { # id, appointment or null, kind, vars
  local v='{}'; [ $# -ge 4 ] && v=$4
  q3 "insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, due_at, vars)
      values ('$1', 'c3000000-0000-0000-0000-000000000010', 'c3000000-0000-0000-0000-000000000011', $2, '$3', 'sms', now() + interval '1 day', '$v')"; }
queued() { # what the case leaves pending, then: the file refuses and nothing changes
  if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the file applied with $1"; exit 1; fi
  [[ "$out" == *CHECKINS_QUEUED* ]] && [ "$(fns)" = "$before_fns" ] && [ "$(tdef)" = none ] || { echo "FAIL expected CHECKINS_QUEUED and nothing changed ($1), got: $out"; exit 1; }; }
task3 c3000000-0000-0000-0000-000000000031 null record_status_update '{"record_title": "your visit", "status_line": "Thanks"}'
queued "an industry check-in queued with no visit"
q3 "delete from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010'"
task3 c3000000-0000-0000-0000-000000000032 "'c3000000-0000-0000-0000-000000000012'" feedback_request
q3 "update public.followup_tasks set created_at = now() - interval '4 days' where id = 'c3000000-0000-0000-0000-000000000032'"
task3 c3000000-0000-0000-0000-000000000033 "'c3000000-0000-0000-0000-000000000012'" post_appointment_follow_up
[ "$("${P[@]}" -c "select string_agg(status, ',' order by id) from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010'")" = "pending,pending" ] \
  || { echo "FAIL fixture: the old rule should have let both check-ins for the visit queue (outside its window)"; exit 1; }
queued "two check-ins queued for one visit"
# a review request queued with no visit is not a check-in, and doesn't stop it
q3 "delete from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010'"
task3 c3000000-0000-0000-0000-000000000034 null record_status_update '{"record_title": "your visit", "review": true}'
"${P[@]}" -f "$F" > /dev/null || { echo "FAIL the file refused with only a review request queued"; exit 1; }
[ "$(fns)" = "$after_fns" ] && [ "$(tdef)" = "$mine" ] || { echo "FAIL the file did not apply"; exit 1; }
task3 c3000000-0000-0000-0000-000000000035 null feedback_request
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = "$after_fns" ] || { echo "FAIL a re-run waited for a check-in queued after the file"; exit 1; }
q3 "delete from public.followup_tasks where business_id = 'c3000000-0000-0000-0000-000000000010';
    delete from public.appointments where business_id = 'c3000000-0000-0000-0000-000000000010';
    delete from public.customers where business_id = 'c3000000-0000-0000-0000-000000000010';
    delete from public.businesses where id = 'c3000000-0000-0000-0000-000000000010'"
echo "PASS check-ins queued before the file with no visit, or beside another for their visit, stop it (CHECKINS_QUEUED) and nothing changes; with none it applies, and a re-run never waits"
