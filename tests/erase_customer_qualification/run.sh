#!/usr/bin/env bash
# Zella Voice: sql/zella_erase_customer_qualification.sql on the isolated build of production's schema (QA-1; never
# production). The flow (flow.sql) fails before the file with the not-null violation (QA-3) and passes after it, on
# production's version of zella_erase_customer and on main's pending versions (#215, #223, both). The rollback restores
# the function exactly (definition, owner, grants). One database per run, dropped by exact name at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_q_$$}
. "$REPO/tests/lib/own_state.sh" zella_erase_customer_qualification zella_erase_customer_resolution_note   # before the pending files of its cases
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
MIG="$REPO/sql/zella_erase_customer_qualification.sql"
RB="$REPO/sql/rollback/zella_erase_customer_qualification_rollback.sql"
FLOW="$REPO/tests/erase_customer_qualification/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc where oid = 'public.zella_erase_customer(uuid,uuid)'::regprocedure"; }
fmd5() { q -c "select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure))"; }

if zown_now; then   # what an erasure does today, whatever replaced the function since
  bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
  . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries "$DB"
  out=$(q -f "$FLOW" 2>&1) && ok "production now: the erasure completes and clears what this file is about, other customers and business untouched, wrong roles refused" || bad "production now: flow: $out"
    echo "erase_customer_qualification: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit
fi

# label, files applied first (main's pending versions), md5 expected after this file
cases=(
  "production|                                                                                          |ba909e6c5fb325f92c7e943739f322c8"
  "with #215|sql/zella_erase_customer_resolution_note.sql                                               |358e371d1c5114fc5d0817ef43749387"
  "with #223|sql/zella_customer_erasure_hold.sql                                                        |5bdfe8bea4e0ab27d041e022aa145540"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql   |3d9807c5e2bfdf797159b1d2a67ec0e9"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want <<< "$c"; want=${want// /}
  bash "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { bad "$label: build"; continue; }
  for f in $pre; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'null value in column "qualification"'* ]] && ok "$label: without the file the erasure fails with the not-null violation" || bad "$label: flow before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(fmd5)" = "$want" ] && ok "$label: new version $want" || bad "$label: md5 $(fmd5)"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: erasure completes, the personal fields the test fills cleared, other customers and business untouched, wrong roles refused" || bad "$label: flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definition, owner and grants exactly" || bad "$label: rollback drift"
  q -f "$MIG" > /dev/null && [ "$(fmd5)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# guards: an unknown version and a wrong isolation level change nothing
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_qualification: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
