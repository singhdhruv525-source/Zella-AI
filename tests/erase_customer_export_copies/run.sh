#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_export_copies on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (PR #680, #684, #686 and the earlier follow ups), on production's version of
# zella_erase_customer and on main's pending #215, #223 and both. The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
# changed function exactly (definition, owner, grants). race.sh copies a table in a second session during the
# erasure. One database per run, dropped by exact name at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_ex_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
MIG="$REPO/sql/zella_erase_customer_export_copies.sql"
RB="$REPO/sql/rollback/zella_erase_customer_export_copies_rollback.sql"
FLOW="$REPO/tests/erase_customer_export_copies/flow.sql"
EVERYTHING="$REPO/tests/erase_customer_everything/flow.sql"
STACK="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql sql/zella_erase_customer_everything.sql sql/zella_erase_customer_call_metadata.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records') order by p.proname"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records')"; }

# label | files of main's pending versions | md5 of zella_erase_customer and zella_erase_customer_records after this file
cases=(
  "production||704a152750ececb04364918742c95251 a7760aac3aea4a53d3c439c4f43735a0"
  "with #215|sql/zella_erase_customer_resolution_note.sql|811c8de1ef96c7b01077a48a82045509 a7760aac3aea4a53d3c439c4f43735a0"
  "with #223|sql/zella_customer_erasure_hold.sql|9e8a9bd6c1bb548f0859724a1db4df6b a7760aac3aea4a53d3c439c4f43735a0"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql|41ab209f4af6abee44c36c3f4004ff95 a7760aac3aea4a53d3c439c4f43735a0"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want <<< "$c"; want=$(echo $want)
  bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { bad "$label: build"; continue; }
  for f in $pre $STACK; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the flow fails" || bad "$label: flow before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(md5s)" = "$want" ] && ok "$label: new versions $want" || bad "$label: md5 $(md5s)"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_export_finish(uuid,uuid,boolean,text,text)'::regprocedure))")" = 77cae5be7336f6b4593b6e57b8c73be3 ] \
    && ok "$label: zella_export_finish reports the stored status (77cae5be)" || bad "$label: finish md5"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: ready exports holding the customer end, exports being made finish and are ended instead of ready, audited; older exports and other businesses untouched; staff refused" || bad "$label: flow: $out"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly" || bad "$label: rollback drift"
  [ "$(q -c "select (to_regprocedure('public.zella_export_erasure_end()') is null and not exists (select 1 from pg_trigger where tgname = 'zella_export_erasure_end'))::text")" = true ] \
    && ok "$label: rollback drops the trigger zella_export_erasure_end and its function" || bad "$label: trigger left after rollback"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_export_finish(uuid,uuid,boolean,text,text)'::regprocedure))")" = 323275293be575c3c43bb3a0982eff14 ] \
    && ok "$label: rollback restores production's zella_export_finish" || bad "$label: finish rollback"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# a table copied by the worker while the erasure runs never keeps the old data (race.sh)
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
out=$(bash "$REPO/tests/erase_customer_export_copies/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "an export copying or finishing during the erasure goes on and is ended, never ready (the jobs are locked first)" || bad "race: $out"

# guards: without the files it stacks on, on an unknown version and outside read committed, nothing changes
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without the files it stacks on (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
# the unknown version is of the guarded function, zella_erase_customer_records, on top of the files it stacks on, so
# the refusal is the version check's, not the missing prerequisite's (CodeAnt nitpick, PR #692)
for f in $STACK; do q -f "$REPO/$f" > /dev/null || bad "guard setup $f"; done
q -c "do \$d\$ begin execute regexp_replace(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure), 'begin', 'begin perform 1;'); end \$d\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *"zella_erase_customer_records(uuid,uuid) is not a version this file was written for"* && "$(snapshot)" == "$before" ]] \
  && ok "an unknown version of zella_erase_customer_records is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_export_copies: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
