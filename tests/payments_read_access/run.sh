#!/usr/bin/env bash
# Exercise the payments migration against the isolated production schema (synthetic rows only).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
DB=zpayments_read_access
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
"$REPO/tests/lib/build_live.sh" "$DB"
psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -v ON_ERROR_STOP=1 -q -f "$HERE/test.sql"
Q=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
RB="$REPO/sql/rollback/zella_payments_read_access_rollback.sql"; MIG="$REPO/sql/zella_payments_read_access.sql"
policy() { "${Q[@]}" -c "select coalesce((select qual from pg_policies where tablename = 'payments' and policyname = 'business members can view payments'), 'none')
  || '/' || has_table_privilege('authenticated', 'public.payments', 'SELECT')"; }
expect_refused() {   # file, code, case name: the run fails with the code and changes nothing
  local before out; before=$(policy)
  if out=$("${Q[@]}" -f "$1" 2>&1); then echo "FAIL $3: it ran"; exit 1; fi
  [[ "$out" == *"$2"* ]] || { echo "FAIL $3: expected $2, got: $out"; exit 1; }
  [ "$(policy)" = "$before" ] || { echo "FAIL $3: something changed"; exit 1; }
  echo "PASS $3"
}
# A. after a real rollback, a missing grant is drift, never reported as success
"${Q[@]}" -f "$RB"; "${Q[@]}" -c "revoke select on public.payments from authenticated"
expect_refused "$RB" ROLLBACK_DRIFT "a restored policy without its grant stops the rollback"
"${Q[@]}" -c "grant select on public.payments to authenticated"; "${Q[@]}" -f "$RB"
# C. while the migration is applied, a same-named policy with another rule stops the rollback
"${Q[@]}" -f "$MIG"
"${Q[@]}" -c "create policy \"business members can view payments\" on public.payments for select to authenticated using (true)"
expect_refused "$RB" ROLLBACK_DRIFT "a different same-named policy stops the rollback"
"${Q[@]}" -c "drop policy \"business members can view payments\" on public.payments"
# B. a database restricted independently (never by this migration): the rollback never reopens member reads
"${Q[@]}" -f "$RB" > /dev/null 2>&1 || true   # back to the start if the marker is still there
"${Q[@]}" -c "drop policy if exists \"business members can view payments\" on public.payments" -c "revoke select on public.payments from authenticated"
"${Q[@]}" -c "delete from public.zella_migration_values where migration = 'zella_payments_read_access'" > /dev/null 2>&1 || true
"${Q[@]}" -f "$MIG"   # accepted as already restricted, changes nothing
expect_refused "$RB" ROLLBACK_BLOCKED "the rollback refuses to reopen reads this migration never removed"
echo "PASS rollback evidence: drift and independent restrictions are refused"

