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
ok "a Zella Voice owner, a super admin, the admin who asked, the business's owner and another business's owner (code-verified sessions) read no export job, copied row or stored file and call no export function (45 probes)"

"${P[@]}" -c "begin; grant select on public.business_export_rows to authenticated;
  create policy zella_test_leak on public.business_export_rows for select to authenticated using (true); commit;" > /dev/null
if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed a read grant on the copied rows"; fi
"${P[@]}" -c "begin; drop policy zella_test_leak on public.business_export_rows; revoke select on public.business_export_rows from authenticated; commit;" > /dev/null
"${P[@]}" -c "create policy zella_test_leak on storage.objects for select to authenticated using (bucket_id = 'business-exports')" > /dev/null
if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed a storage policy on the export bucket"; fi
"${P[@]}" -c "drop policy zella_test_leak on storage.objects" > /dev/null
# CodeAnt (#258): the two functions that trust the acting admin's id they are given
for f in "zella_export_request(uuid, uuid, text)" "zella_export_decide(uuid, uuid, boolean, text)"; do
  "${P[@]}" -c "grant execute on function public.$f to authenticated" > /dev/null
  if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed a grant on $f"; fi
  "${P[@]}" -c "revoke execute on function public.$f from authenticated" > /dev/null
  "${P[@]}" -c "grant execute on function public.$f to anon" > /dev/null
  if "${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1; then fail "the test missed an anonymous grant on $f"; fi
  "${P[@]}" -c "revoke execute on function public.$f from anon" > /dev/null
done
"${P[@]}" -f "$HERE/cases.sql" > /dev/null || fail "the copy was not put back"
ok "the test fails when a read path is opened on purpose (copied rows, the export bucket, then a grant on the request and decide functions), and passes again once closed"
# with D-88 applied (the owner's download): staff still reach nothing
[ "$("${P[@]}" -c "select to_regprocedure('public.zella_export_left_out()') is null")" = f ] || "${P[@]}" -f "$REPO/sql/zella_export_list.sql" > /dev/null
"${P[@]}" -f "$REPO/sql/zella_export_owner_delivery.sql" > /dev/null
"${P[@]}" -f "$HERE/cases.sql" > /dev/null || fail "staff reached export content with D-88 applied"
ok "with sql/zella_export_owner_delivery.sql applied, the same 45 probes still reach nothing"
# its deploy steps (#258, step 2), run exactly as written: it counts the exports that could still have a
# link the old export_download signed (ready and not expired), and says when the last ends. A fixture, rolled back.
SEC=$(cat "${DOC:-$REPO/docs/admin/deploy-steps/202612231100-exports-staff-cannot-download.md}" | tr '\n' ' ' | sed 's/  */ /g')
CQ=$(grep -o '`select count(\*), max(expires_at) from public.business_export_jobs [^`]*`' <<< "$SEC" | sed -e 's/^`//' -e 's/`$//' -e 's/;$//') || true
[ -n "$CQ" ] || fail "no read-only count of exports with live links in its deploy steps"
# CodeAnt P2 (#258, 6 Dec): only exports already ready at step 1 can hold an old link, so the count is bounded by the
# step 1 cutoff (psql variable :'cutoff', recorded at step 1); an export that became ready after it is not counted
[[ "$CQ" == *":'cutoff'"* ]] || fail "the count is not bounded by the step 1 cutoff"
CQ=$(sed "s/:'cutoff'/(now() - interval '1 hour')::text/" <<< "$CQ")
c=$("${P[@]}" -c "begin" -c "insert into public.business_export_jobs (business_name, status, requested_by, request_reason, finished_at, expires_at) values
  ('Live', 'ready', gen_random_uuid(), 'test only', now() - interval '1 day', now() + interval '6 days'), ('Old', 'ready', gen_random_uuid(), 'test only', now() - interval '8 days', now() - interval '1 day'),
  ('Asked', 'requested', gen_random_uuid(), 'test only', null, null), ('Gone', 'expired', gen_random_uuid(), 'test only', now() - interval '8 days', now() - interval '1 day'),
  ('After', 'ready', gen_random_uuid(), 'test only', now() - interval '10 minutes', now() + interval '7 days')" \
  -c "select n = 1 and (last - now()) between interval '5 days 23 hours' and interval '6 days' from ($CQ) x(n, last)" -c "rollback" 2>&1) || fail "the deploy order's count fails: $c"
[ "$(tail -n1 <<< "$c")" = "t" ] || fail "the deploy order's count is not 1 live ready export ending in 6 days: $c"
ok "the deploy order's count of exports with links still live and their last end run as written (1 of 5: ready at the step 1 cutoff and not expired)"
# CodeAnt P1 (#258, 6 Dec): the old function could sign new links while a deploy waited for that count, so link
# signing closes first: step 1 deploys owner-provision-business, and the count comes after it, never as a wait before it
s1=$(grep -o '1\. Deploy `owner-provision-business` first' <<< "$SEC") || true
[ -n "$s1" ] || fail "the deploy order doesn't close link signing (owner-provision-business) as step 1"
[[ "$SEC" == *"2. Read only, right after step 1"* ]] || fail "the count is not the step after closing the signing"
[[ "$SEC" != *"Don't start step 2 until this count is 0."* ]] || fail "the deploy order still waits for the count while links can be signed"
ok "the deploy order closes link signing first, then counts the exports that could still have an earlier link"
echo "ALL PASSED ($pass checks)"
