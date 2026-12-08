#!/usr/bin/env bash
# Zella Voice: sql/zella_erase_customer_everything.sql (owner decision D-139) on the isolated build of production's
# schema (QA-1; never production). Each case applies PR #680's and PR #684's files first (on production's version and
# on main's pending #215, #223, both). The flow (flow.sql) fails before this file (QA-3) and passes after it: nothing
# about the target is left in any table the erasure covers, and every row of another customer and another business is
# unchanged. The rollback restores zella_erase_customer and zella_fulfil_data_rights_request exactly (definition,
# owner, grants) and drops the new function. race.sh books an appointment while the erasure runs (two sessions).
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_ev_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_ev_tpl_$$_$RANDOM}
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
  zclaim_psql -c "drop database \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(zclaim_oid "$1")" ] \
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
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_everything.sql"
RB="$REPO/sql/rollback/zella_erase_customer_everything_rollback.sql"
FLOW="$REPO/tests/erase_customer_everything/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
# a fingerprint that could not be read fails the run (never two empty reads compared as equal)
snapshot() { q -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc where oid in ('public.zella_erase_customer(uuid,uuid)'::regprocedure, 'public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure) order by oid" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
helper() { q -c "select to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is not null"; }
fmd5() { q -c "select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure))"; }

# label, files applied first (main's pending versions, then PR #680's and #684's files), md5 expected after this file
Q="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql"
cases=(
  "production|$Q                                                                                          |4c2171c8f9aeb3ed2d061b77330a9c4b"
  "with #215|sql/zella_erase_customer_resolution_note.sql $Q                                               |d8df360673f0f71891abb644f8978822"
  "with #223|sql/zella_customer_erasure_hold.sql $Q                                                        |b4583db643d9b12ffc44d8707043adcc"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql $Q   |defe88289f27f44721f2f5ab531d6d70"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want <<< "$c"; want=${want// /}
  zclaim_build > /dev/null || { bad "$label: build"; continue; }
  for f in $pre; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the erasure leaves data behind" || bad "$label: flow before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(fmd5)" = "$want" ] && ok "$label: new version $want" || bad "$label: md5 $(fmd5)"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure))")" = c63e4a461987dc90c41edd5f0e09f75f ] && ok "$label: zella_erase_customer_records at c63e4a46" || bad "$label: helper md5"
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_erase_customer_records(uuid,uuid)', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")" = f ] && ok "$label: nobody but its owner can call zella_erase_customer_records" || bad "$label: helper grants"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure))")" = 1c641c8d8181871e4cbf6755f1c378c0 ] && ok "$label: zella_fulfil_data_rights_request at 1c641c8d" || bad "$label: fulfil md5"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: nothing about the customer left in any covered table, other customer and other business untouched, wrong roles refused" || bad "$label: flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && [ "$(helper)" = f ] && ok "$label: rollback restores definition, owner and grants exactly and drops the new function" || bad "$label: rollback drift"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure))")" = ba75daeee40c586aa63d36f6a0ed57a6 ] && ok "$label: rollback restores production's zella_fulfil_data_rights_request" || bad "$label: fulfil rollback"
  q -f "$MIG" > /dev/null && [ "$(fmd5)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# an appointment booked while the erasure runs is erased too: the erasure waits for it (race.sh)
zclaim_build > /dev/null && for f in $Q; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
out=$(bash "$REPO/tests/erase_customer_everything/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "an appointment booked during the erasure is erased too (the customer row is locked first)" || bad "race: $out"

# without PR #680's and #684's files first (production's version as it is), this file refuses and changes nothing
zclaim_build > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" && "$(helper)" == f ]] && ok "refused on production's version without PR #680's and #684's files first (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
# guards: an unknown version and a wrong isolation level change nothing
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_everything: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
