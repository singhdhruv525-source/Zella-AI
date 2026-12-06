#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_unkeyed_copies on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (PR #680, #684, #686 and the earlier follow ups), on production's version of
# zella_erase_customer and on main's pending #215, #223 and both. The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
# changed function exactly (definition, owner, grants). One database per run, dropped by exact name at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_uk_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
MIG="$REPO/sql/zella_erase_customer_unkeyed_copies.sql"
RB="$REPO/sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql"
FLOW="$REPO/tests/erase_customer_unkeyed_copies/flow.sql"
EVERYTHING="$REPO/tests/erase_customer_everything/flow.sql"
STACK="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql sql/zella_erase_customer_everything.sql sql/zella_erase_customer_call_metadata.sql sql/zella_erase_customer_export_copies.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_erase_redact_json') order by p.proname"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_erase_redact_json')"; }

# label | files of main's pending versions | md5 of zella_erase_customer and zella_erase_customer_records after this file
cases=(
  "production||704a152750ececb04364918742c95251 d1acd9345f9fc44b96e161f37c61ecf4 4f3a2a6a6824a274e05facbd9ca11ed0"
  "with #215|sql/zella_erase_customer_resolution_note.sql|811c8de1ef96c7b01077a48a82045509 d1acd9345f9fc44b96e161f37c61ecf4 4f3a2a6a6824a274e05facbd9ca11ed0"
  "with #223|sql/zella_customer_erasure_hold.sql|9e8a9bd6c1bb548f0859724a1db4df6b d1acd9345f9fc44b96e161f37c61ecf4 4f3a2a6a6824a274e05facbd9ca11ed0"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql|41ab209f4af6abee44c36c3f4004ff95 d1acd9345f9fc44b96e161f37c61ecf4 4f3a2a6a6824a274e05facbd9ca11ed0"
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
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_erase_redact_json(jsonb)', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")" = f ] && ok "$label: nobody but its owner can call zella_erase_redact_json" || bad "$label: redact grants"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: rows carrying the customer's ids are redacted (alerts, notifications, events, workflow runs, Meta events, usage problems, audit values); pending ones stopped; untied rows, other customer and business untouched; staff refused" || bad "$label: flow: $out"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly and drops zella_erase_redact_json" || bad "$label: rollback drift"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# guards: without the files it stacks on, on an unknown version and outside read committed, nothing changes
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without the files it stacks on (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_unkeyed_copies: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
