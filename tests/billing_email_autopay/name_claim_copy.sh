#!/usr/bin/env bash
# A copy of #740's tests/lib/name_claim.sh (branch claude/resend-lock-order-name-claim, e831938a), for
# tests/billing_email_autopay/run.sh until #740 merges (CodeAnt nitpick on #687, run.sh:50). Once #740 is on main, run.sh
# sources tests/lib/name_claim.sh instead and this file is deleted. One change from #740's text: after a drop, the
# lookup that shows the name is gone must itself succeed (its exit status is checked), so a lookup that failed can't
# read as "dropped" (tests/billing_email_autopay/claim_test.sh); #740's library should take the same change.
#
# Test database names claimed for a whole run: one shared implementation (#740), so each suite stops carrying its own
# copy (CodeAnt kept finding edge cases in each). Sourced by a test script; isolated test server only (QA-1).
#
#   . "$REPO/tests/billing_email_autopay/name_claim_copy.sh"
#   zclaim_init "$DB" "$ZPG_TEMPLATE"   # isolation check, then the claims; refuses (exit 1) with a plain message
#   zclaim_build [--until <migration>]  # build_live.sh "$DB" ...; the OIDs are recorded whether or not it finished
#   zclaim_record                       # after a build made elsewhere (for example inside a fixture): record the OIDs
#   zclaim_fail "message"               # a failure that must fail the run (a fingerprint that could not be read, ...)
#   zclaim_check                        # the claim session still holds the names, else the run fails (exit 1)
#   ZCLAIM_STATUS                       # the run's own result, set by the script before it exits (0 = passed)
#   zclaim_on_exit                      # optional, defined by the script: its own cleanup, run at exit before the drops end
#   The library owns the EXIT trap (set by zclaim_init); a script never sets its own after it.
#
# What it guarantees:
#   - the isolation check (tests/lib/isolated_guard.sh) runs before any connection: a host that isn't a local socket
#     directory is refused before psql is started at all, and a socket that isn't the isolated cluster is refused
#     before the claim session opens;
#   - both names, the database and the template, are claimed with a session advisory lock on 'zella_test_db:<name>' in
#     one psql session kept open for the whole run, whether or not they exist. A name another run holds refuses the run
#     ("another run is using the name ..."); a session that could not be opened refuses with psql's own message; a
#     failed existence check refuses ("could not check whether database ... exists"); an existing database name is
#     refused (this run makes its own). Whether the template is new (this run makes it) is decided after its claim;
#   - ZELLA_NAME_CLAIMED (the names) and ZELLA_NAME_CLAIM_PID (the claim session's server process) are exported, and
#     tests/lib/build_live.sh checks that that live session really holds each name before it skips its own claim check
#     (the variables alone prove nothing);
#   - before every build (zclaim_build, or zclaim_check before a fixture's build) and at cleanup, the claim session is
#     checked: if it has ended, ZELLA_NAME_CLAIMED is unset and the run fails;
#   - cleanup drops only what this run made: a database whose OID was recorded is dropped only while that name still
#     has that OID; one that was never recorded (a build that failed after making it, the template included) is looked
#     up by name only while this run still holds its claim and the name didn't exist before the claim. A template a
#     caller passed in that already existed is never dropped. A failed drop, a lost claim session, or a zclaim_fail
#     makes the run fail (exit 1), whatever its checks said.
[ -n "${ZCLAIM_LOADED:-}" ] && return 0
ZCLAIM_LOADED=1
ZCLAIM_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null   # made by zclaim_init (sourcing alone, as build_live.sh does, makes nothing)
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
  # dropped only when the drop succeeded and a lookup that itself succeeded finds the name gone (a failed lookup prints
  # nothing too, and must not read as "dropped")
  zclaim_psql -c "drop database \"$1\" with (force)" > /dev/null 2>&1 && o=$(zclaim_oid "$1") && [ -z "$o" ] \
    || zclaim_fail "cleanup: $1 could not be dropped; drop it by this exact name"; }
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
