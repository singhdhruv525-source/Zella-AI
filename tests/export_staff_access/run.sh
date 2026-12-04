#!/usr/bin/env bash
# Proves on an ISOLATED copy of production's database (never production) that Zella Voice staff can't reach a
# business's export content (owner decision, 4 Dec 2026; PRV-3): tests/export_staff_access/cases.sql passes, and it
# fails when a read path is opened on purpose (a grant and an allow-all policy on the copied rows, then a storage
# policy on the export bucket), so the test can catch a leak.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zpr_export_staff_$$   # one database per run, dropped at the end
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
pass=0; ok() { echo "PASS $1"; pass=$((pass + 1)); }
fail() { echo "FAIL $1"; exit 1; }

"${P[@]}" -f "$HERE/cases.sql" > /dev/null || fail "staff reached export content on production's schema"
ok "a Zella Voice owner, a super admin, the admin who asked, the business's owner and another business's owner (code-verified sessions) read no export job, copied row or stored file and call no export function (35 probes)"

"${P[@]}" -c "begin; grant select on public.business_export_rows to authenticated;
  create policy zella_test_leak on public.business_export_rows for select to authenticated using (true); commit;" > /dev/null
if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed a read grant on the copied rows"; fi
"${P[@]}" -c "begin; drop policy zella_test_leak on public.business_export_rows; revoke select on public.business_export_rows from authenticated; commit;" > /dev/null
"${P[@]}" -c "create policy zella_test_leak on storage.objects for select to authenticated using (bucket_id = 'business-exports')" > /dev/null
if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed a storage policy on the export bucket"; fi
"${P[@]}" -c "drop policy zella_test_leak on storage.objects" > /dev/null
"${P[@]}" -f "$HERE/cases.sql" > /dev/null || fail "the copy was not put back"
ok "the test fails when a read path is opened on purpose (copied rows, then the export bucket), and passes again once closed"
# with D-88 applied (the owner's download): staff still reach nothing
"${P[@]}" -f "$REPO/sql/zella_export_owner_delivery.sql" > /dev/null
"${P[@]}" -f "$HERE/cases.sql" > /dev/null || fail "staff reached export content with D-88 applied"
ok "with sql/zella_export_owner_delivery.sql applied, the same 35 probes still reach nothing"
echo "ALL PASSED ($pass checks)"
