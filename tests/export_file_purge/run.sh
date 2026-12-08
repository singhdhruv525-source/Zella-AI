#!/usr/bin/env bash
# Zella Voice: sql/zella_export_file_purge.sql on the isolated build of production's schema (QA-1; never production). The
# flow (flow.sql) fails before the file (QA-3) and passes after it. The rollback removes everything the file added and
# runs twice; the guards refuse another definition and any isolation level but read committed. Run-unique database and
# template names, claimed for the whole run; only what the run made is dropped, by its OID. The worker side is tested by web/supabase/functions/business-export/purge_test.ts.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_export_purge_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_export_purge_tpl_$$_$RANDOM}
# a ZER_DB naming a database that already exists (another test's template such as zlive) is refused by the claim below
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
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_export_file_purge.sql"; RB="$REPO/sql/rollback/zella_export_file_purge_rollback.sql"; FLOW="$REPO/tests/export_file_purge/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
added() { q -c "select (to_regclass('public.export_file_purges') is not null)::int + (to_regprocedure('public.zella_export_files_purge_claim(integer)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_result(uuid,uuid,boolean,text)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_dispatch(uuid,uuid)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_hold_alert()') is not null)::int
                + (select count(*) from pg_trigger where tgname = 'zella_export_files_purge_hold_alert')
                + (select count(*) from public.platform_settings where key = 'export_file_purge_live')"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'zella_export_files_purge%'"; }
WANT="e2781fdd7018c0047839f70674b1c415 df174344c35a0ec7209cec56cfe29de7 143f23365396b5f13a74d8e702e280be 8cdd814285fa1a4884375a68292c4a79"
CASES="$REPO/tests/export_file_purge/review_cases.sql"; NOW="$REPO/tests/export_file_purge/erasure_now.sql"
# the erasure files this file stacks on (it changes zella_erase_customer_records, D-264), applied after every build
STACK="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql sql/zella_erase_customer_everything.sql sql/zella_erase_customer_call_metadata.sql sql/zella_erase_customer_export_copies.sql sql/zella_erase_customer_unkeyed_copies.sql sql/zella_erase_customer_other_refs.sql"
build() { zclaim_build > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null || return 1; done; }

build || { bad "build"; exit 1; }
out=$(q -f "$FLOW" 2>&1); [ $? -ne 0 ] && [ "$(added)" = 0 ] && ok "without the file the flow fails" || bad "flow before the file: $out"
q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "applies, and again" || bad "apply"
[ "$(md5s)" = "$WANT" ] && ok "functions at this file's versions" || bad "md5 $(md5s)"
[ "$(q -c "select value from public.platform_settings where key = 'export_file_purge_live'")" = false ] && ok "the switch is added off" || bad "switch"
out=$(q -f "$CASES" 2>&1) && ok "a deleted business's exports still purged; a hold placed after the claim wins (held), after 'go' alerts; abandoned claims count as failures, partial batches don't" || bad "review cases: $out"
out=$(q -f "$NOW" 2>&1) && ok "an export holding an erased customer is queued by the erasure and handed out first; nothing is queued while the switch is off (D-264)" || bad "erasure now: $out"
out=$(q -f "$FLOW" 2>&1) && ok "expired, failed and erased exports' files go through the queue; batch limit, legal holds, retries, alert, audit; another export's or business's files never handed out; server only" || bad "flow: $out"
q -c "update public.platform_settings set value = 'true' where key = 'export_file_purge_live'" > /dev/null
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(added)" = 7 ]] && ok "the rollback refuses while the switch is on" || bad "rollback while on: $out"
q -c "update public.platform_settings set value = 'false' where key = 'export_file_purge_live'" > /dev/null
q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && [ "$(added)" = 0 ] && ok "rolls back everything it added, and again" || bad "rollback"
[ "$(q -c "select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure))")" = b98a64272fe24582fb6e2dc9e5e36d7d ] \
  && ok "the rollback restores zella_erase_customer_records exactly (D-139 follow up 4's b98a6427)" || bad "records after the rollback"
q -f "$MIG" > /dev/null && [ "$(md5s)" = "$WANT" ] && ok "applies again after the rollback" || bad "reapply"
q -f "$RB" > /dev/null
q -c "create function public.zella_export_files_purge_claim(p_limit integer default 20) returns jsonb language sql as \$f\$ select '{}'::jsonb \$f\$" > /dev/null
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q -c "select to_regclass('public.export_file_purges') is null")" = t ] && ok "another definition is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
q -c "drop function public.zella_export_files_purge_claim(integer)" > /dev/null
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "export_file_purge: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
