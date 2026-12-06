#!/usr/bin/env bash
# Zella Voice: sql/zella_erase_customer_everything.sql (owner decision D-139) on the isolated build of production's
# schema (QA-1; never production). Each case applies PR #680's and PR #684's files first (on production's version and
# on main's pending #215, #223, both). The flow (flow.sql) fails before this file (QA-3) and passes after it: nothing
# about the target is left in any table the erasure covers, and every row of another customer and another business is
# unchanged. The rollback restores zella_erase_customer and zella_fulfil_data_rights_request exactly (definition,
# owner, grants) and drops the new function. race.sh books an appointment while the erasure runs (two sessions).
# One database per run, dropped by exact name at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_ev_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
MIG="$REPO/sql/zella_erase_customer_everything.sql"
RB="$REPO/sql/rollback/zella_erase_customer_everything_rollback.sql"
FLOW="$REPO/tests/erase_customer_everything/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc where oid in ('public.zella_erase_customer(uuid,uuid)'::regprocedure, 'public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure) order by oid"; }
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
  bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { bad "$label: build"; continue; }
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
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null && for f in $Q; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
out=$(bash "$REPO/tests/erase_customer_everything/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "an appointment booked during the erasure is erased too (the customer row is locked first)" || bad "race: $out"

# without PR #680's and #684's files first (production's version as it is), this file refuses and changes nothing
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" && "$(helper)" == f ]] && ok "refused on production's version without PR #680's and #684's files first (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
# guards: an unknown version and a wrong isolation level change nothing
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_everything: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
