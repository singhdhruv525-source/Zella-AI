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
ok "a Zella Voice owner, a super admin, the admin who asked, the business's owner and another business's owner (code-verified sessions) read no export job, copied row or stored file and call no export function (30 probes)"

"${P[@]}" -c "begin; grant select on public.business_export_rows to authenticated;
  create policy zella_test_leak on public.business_export_rows for select to authenticated using (true); commit;" > /dev/null
if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed a read grant on the copied rows"; fi
"${P[@]}" -c "begin; drop policy zella_test_leak on public.business_export_rows; revoke select on public.business_export_rows from authenticated; commit;" > /dev/null
"${P[@]}" -c "create policy zella_test_leak on storage.objects for select to authenticated using (bucket_id = 'business-exports')" > /dev/null
if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed a storage policy on the export bucket"; fi
"${P[@]}" -c "drop policy zella_test_leak on storage.objects" > /dev/null
"${P[@]}" -f "$HERE/cases.sql" > /dev/null || fail "the copy was not put back"
ok "the test fails when a read path is opened on purpose (copied rows, then the export bucket), and passes again once closed"
# docs/admin/DEPLOY_ORDER.md (#258, step 1), run exactly as written: it counts the exports that could still have a
# link the old export_download signed (ready and not expired), and nothing else. A fixture, rolled back.
CQ=$(awk '/^## /{s = ($0 ~ /^## Business exports: Zella Voice staff/)} s' "${DOC:-$REPO/docs/admin/DEPLOY_ORDER.md}" | tr '\n' ' ' \
  | grep -o '`select count(\*) from public.business_export_jobs [^`]*`' | sed -e 's/^`//' -e 's/`$//' -e 's/  */ /g') || true
[ -n "$CQ" ] || fail "no read-only count of exports with live links in docs/admin/DEPLOY_ORDER.md"
c=$("${P[@]}" -c "begin" -c "insert into public.business_export_jobs (business_name, status, requested_by, request_reason, expires_at) values
  ('Live', 'ready', gen_random_uuid(), 'test only', now() + interval '6 days'), ('Old', 'ready', gen_random_uuid(), 'test only', now() - interval '1 day'),
  ('Asked', 'requested', gen_random_uuid(), 'test only', null), ('Gone', 'expired', gen_random_uuid(), 'test only', now() - interval '1 day')" \
  -c "$CQ" -c "rollback" 2>&1) || fail "the deploy order's count fails: $c"
[ "$(tail -n1 <<< "$c")" = "1" ] || fail "the deploy order's count is not 1 for one live ready export: $c"
ok "the deploy order's count of exports with links still live runs as written (1 of 4: ready and not expired)"
# CodeAnt P1 (#258): the old links can't be revoked by the deploy, so the deploy waits until that count is 0, and the
# section says when it reaches 0 (a read-only query of the latest expiry) and never offers to deploy above 0
SEC=$(awk '/^## /{s = ($0 ~ /^## Business exports: Zella Voice staff/)} s' "${DOC:-$REPO/docs/admin/DEPLOY_ORDER.md}" | tr '\n' ' ' | sed 's/  */ /g')
[[ "$SEC" == *"Don't start step 2 until this count is 0."* ]] || fail "the deploy order doesn't wait for the count to be 0"
[[ "$SEC" == *'`select max(expires_at) from public.business_export_jobs where status = '"'ready'"' and expires_at > now();`'* ]] || fail "the deploy order doesn't say when the count reaches 0"
[[ "$SEC" != *"let those links run out with their export, or"* ]] || fail "the deploy order still offers to deploy with live links"
MQ=$(grep -o '`select max(expires_at) from public.business_export_jobs [^`]*`' <<< "$SEC" | sed -e 's/^`//' -e 's/`$//' -e 's/;$//') || true
m=$("${P[@]}" -c "begin" -c "insert into public.business_export_jobs (business_name, status, requested_by, request_reason, expires_at) values
  ('Live', 'ready', gen_random_uuid(), 'test only', now() + interval '6 days'), ('Old', 'ready', gen_random_uuid(), 'test only', now() - interval '1 day')" \
  -c "select (($MQ) - now()) between interval '5 days 23 hours' and interval '6 days'" -c "rollback" 2>&1) || fail "the deploy order's end time query fails: $m"
[ "$(tail -n1 <<< "$m")" = "t" ] || fail "the deploy order's end time is not the live export's expiry: $m"
ok "the deploy order waits until no export can still have an old link (count 0), says when that is, and never deploys above 0"
echo "ALL PASSED ($pass checks)"
