#!/usr/bin/env bash
# Zella Voice: sql/zella_erase_customer_lost_reason.sql (owner decision D-135) on the isolated build of production's
# schema (QA-1; never production). Each case applies PR #680's sql/zella_erase_customer_qualification.sql first (on
# production's version and on main's pending #215, #223, both). The flow (flow.sql) fails before this file because
# lost_reason is left (QA-3) and passes after it; relost.sql fails before it because marking the erased customer lost
# writes a reason back, and passes after it (CUSTOMER_ERASED). The rollback restores both functions exactly
# (definition, owner, grants). One database per run, dropped by exact name at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_lr_$$}
. "$REPO/tests/lib/own_state.sh" zella_erase_customer_lost_reason zella_erase_customer_resolution_note   # before the pending files of its cases
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
MIG="$REPO/sql/zella_erase_customer_lost_reason.sql"
RB="$REPO/sql/rollback/zella_erase_customer_lost_reason_rollback.sql"
FLOW="$REPO/tests/erase_customer_lost_reason/flow.sql"
RELOST="$REPO/tests/erase_customer_lost_reason/relost.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(oid), proowner, proacl from pg_proc where oid in ('public.zella_erase_customer(uuid,uuid)'::regprocedure, 'public.zella_set_lead_stage(uuid,text,text,integer)'::regprocedure) order by oid"; }
smd5() { q -c "select md5(pg_get_functiondef('public.zella_set_lead_stage(uuid,text,text,integer)'::regprocedure))"; }
STAGE_WANT=3b2a5c1d9ea7a8e884f8d372cbd12e02
fmd5() { q -c "select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure))"; }

if zown_now; then   # what an erasure does today, whatever replaced the function since
  bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
  . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries "$DB"
  out=$(q -f "$FLOW" 2>&1) && ok "production now: the erasure completes and clears what this file is about, other customers and business untouched, wrong roles refused" || bad "production now: flow: $out"
  out=$(q -f "$RELOST" 2>&1) && ok "production now: an erased customer can't be marked lost again (CUSTOMER_ERASED)" || bad "production now: relost: $out"
  echo "erase_customer_lost_reason: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit
fi

# label, files applied first (main's pending versions, then PR #680's file), md5 expected after this file
Q=sql/zella_erase_customer_qualification.sql
cases=(
  "production|$Q                                                                                          |10a0c8c72a742121f30d39cdeede5c35"
  "with #215|sql/zella_erase_customer_resolution_note.sql $Q                                               |2970037ddd43de9697b76db73e8f5d44"
  "with #223|sql/zella_customer_erasure_hold.sql $Q                                                        |580c04d202388b9e9f4e1b01f8e0730c"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql $Q   |6448460379d947aa784efe481b965caa"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want <<< "$c"; want=${want// /}
  bash "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { bad "$label: build"; continue; }
  for f in $pre; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL: lost_reason left after erasure'* ]] && ok "$label: without the file the erasure leaves lost_reason" || bad "$label: flow before the file: $out"
  out=$(q -f "$RELOST" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL: lost reason written back after erasure'* ]] && ok "$label: without the file marking the erased customer lost writes a reason back" || bad "$label: relost before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(fmd5)" = "$want" ] && ok "$label: new version $want" || bad "$label: md5 $(fmd5)"
  [ "$(smd5)" = "$STAGE_WANT" ] && ok "$label: zella_set_lead_stage at $STAGE_WANT" || bad "$label: stage md5 $(smd5)"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: erasure clears lost_reason, other customers and business untouched, wrong roles refused" || bad "$label: flow: $out"
  out=$(q -f "$RELOST" 2>&1) && ok "$label: an erased customer can't be marked lost again (CUSTOMER_ERASED), other businesses get NOT_ALLOWED, other customers still can" || bad "$label: relost: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definition, owner and grants exactly" || bad "$label: rollback drift"
  q -f "$MIG" > /dev/null && [ "$(fmd5)" = "$want" ] && [ "$(smd5)" = "$STAGE_WANT" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# without PR #680's file first (production's version as it is), this file refuses and changes nothing
bash "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without PR #680's file first (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
# an unknown zella_set_lead_stage version: refused, nothing changes (zella_erase_customer included)
bash "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null && q -f "$REPO/$Q" > /dev/null || bad "build for the stage guard"
q -c "create or replace function public.zella_set_lead_stage(p_customer_id uuid, p_stage text, p_reason text default null, p_reengage_days integer default null) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH*zella_set_lead_stage* && "$(snapshot)" == "$before" ]] && ok "an unknown zella_set_lead_stage version is refused (VERSION_MISMATCH), nothing changes" || bad "stage guard: $out"
# guards: an unknown version and a wrong isolation level change nothing
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_lost_reason: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
