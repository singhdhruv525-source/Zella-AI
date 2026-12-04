#!/usr/bin/env bash
# Tests sql/zella_export_summary_privacy.sql (CodeRabbit PR #224) on an ISOLATED copy of production's database, never
# production: the cases fail without the file; the file refuses a drifted function, anything but read committed and a
# sensitive business's running or resumable export; it applies twice; the cases pass; the rollback (twice, through
# sql/rollback/run.sh) restores the function and its grants exactly and refuses drift and exports in progress; the
# file applies again after it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zpr_export_summary_$$   # one database per run, dropped at the end
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -v ON_ERROR_ROLLBACK=off)
MIG="$REPO/sql/zella_export_summary_privacy.sql"
RB="$REPO/sql/rollback/zella_export_summary_privacy_rollback.sql"
FN="'public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure"
state() { "${P[@]}" -c "select pg_get_functiondef(oid), proacl, proowner, provolatile from pg_proc where oid = $FN"; }
archived() { "${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_export_summary_privacy'"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
pass=0; ok() { echo "PASS $1"; pass=$((pass + 1)); }
fail() { echo "FAIL $1"; exit 1; }

[ "$("${P[@]}" -c "select md5(pg_get_functiondef($FN))")" = 4adac74824a52691f0c50d87b4109dbb ] || fail "the isolated copy is not production's export function"
before=$(state)
"${P[@]}" -f "$HERE/cases.sql" > /dev/null 2>&1 && fail "the cases passed without the file"
ok "the cases fail on production's export function (the finding is real)"

for f in "$MIG" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then fail "$(basename "$f") ran at repeatable read"; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || fail "$(basename "$f") at repeatable read: $out"
done
grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$MIG" \
  && grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$RB" || fail "the schema change lock is missing"
[ "$(state)" = "$before" ] || fail "a refused run changed the function"
ok "the file and the rollback take the schema change lock and refuse anything but read committed"

# a sensitive business's export in progress (running, or approved with a start: it resumes with the old copies)
SENS=$("${P[@]}" -c "insert into public.businesses (name, industry_id) select 'In progress dental', id from public.industries where slug = 'dental' returning id")
for st in "running" "approved"; do
  JOB=$("${P[@]}" -c "insert into public.business_export_jobs (business_id, business_name, status, requested_by, request_reason, started_at)
                      values ('$SENS', 'In progress dental', '$st', gen_random_uuid(), 'test export', now()) returning id")
  s0=$(state); a0=$(archived)
  if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file ran while a sensitive export was $st"; fi
  [[ "$out" == *EXPORT_IN_PROGRESS* && "$(state)" == "$s0" && "$(archived)" == "$a0" ]] || fail "the file with a $st export: $out"
  "${P[@]}" -c "update public.business_export_jobs set status = 'failed' where id = '$JOB'" > /dev/null
done
ok "the file refuses while a sensitive business's export is running or resumable, changing nothing (EXPORT_IN_PROGRESS)"
"${P[@]}" -c "alter function public.zella_export_rows(uuid,uuid,text,text,integer) stable" > /dev/null
drift=$(state)
if out=$("${P[@]}" -f "$MIG" 2>&1); then fail "the file applied over a drifted function"; fi
[[ "$out" == *VERSION_MISMATCH* && "$(state)" == "$drift" && "$(archived)" == 0 ]] || fail "drift refusal: $out"
"${P[@]}" -c "alter function public.zella_export_rows(uuid,uuid,text,text,integer) volatile" > /dev/null
[ "$(state)" = "$before" ] || fail "could not restore the function after the drift check"
ok "the file refuses a drifted function and changes nothing (VERSION_MISMATCH)"

"${P[@]}" -f "$MIG" > /dev/null; after=$(state)
"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] && [ "$(archived)" = 1 ] || fail "the second run changed something"
[ "$("${P[@]}" -c "select md5(pg_get_functiondef($FN))")" = 578292c0dbec2ae13022a3f15cbc452b ] || fail "unexpected new md5"
[ "$("${P[@]}" -c "select not has_function_privilege('anon', $FN, 'execute')
     and not has_function_privilege('authenticated', $FN, 'execute')")" = t ] || fail "grants changed"
ok "the file applies twice with the same result; still server only"

"${P[@]}" -f "$HERE/cases.sql" > /dev/null
ok "cases: a sensitive business's export has no call, insight or callback summary (rows kept); other industries keep every summary and transcript"

# a sensitive business's export in progress (running, or approved with a start: it resumes with the old copies)
SENS2=$("${P[@]}" -c "insert into public.businesses (name, industry_id) select 'In progress dental', id from public.industries where slug = 'dental' returning id")
for st in "running" "approved"; do
  JOB=$("${P[@]}" -c "insert into public.business_export_jobs (business_id, business_name, status, requested_by, request_reason, started_at)
                      values ('$SENS2', 'In progress dental', '$st', gen_random_uuid(), 'test export', now()) returning id")
  s0=$(state); a0=$(archived)
  if out=$(rollback 2>&1); then fail "the rollback ran while a sensitive export was $st"; fi
  [[ "$out" == *EXPORT_IN_PROGRESS* && "$(state)" == "$s0" && "$(archived)" == "$a0" ]] || fail "the rollback with a $st export: $out"
  "${P[@]}" -c "update public.business_export_jobs set status = 'failed' where id = '$JOB'" > /dev/null
done
ok "the rollback refuses while a sensitive business's export is running or resumable, changing nothing (EXPORT_IN_PROGRESS)"
"${P[@]}" -c "alter function public.zella_export_rows(uuid,uuid,text,text,integer) stable" > /dev/null
drift=$(state)
if out=$(rollback 2>&1); then fail "the rollback ran over a drifted function"; fi
[[ "$out" == *ROLLBACK_DRIFT* && "$(state)" == "$drift" && "$(archived)" == 1 ]] || fail "rollback drift refusal: $out"
"${P[@]}" -c "alter function public.zella_export_rows(uuid,uuid,text,text,integer) volatile" > /dev/null
[ "$(state)" = "$after" ] || fail "could not restore the function after the rollback drift check"
ok "the rollback refuses a drifted function and changes nothing (ROLLBACK_DRIFT)"

rollback > /dev/null; rollback > /dev/null
[ "$(state)" = "$before" ] && [ "$(archived)" = 0 ] || fail "the rollback did not restore production's function exactly"
ok "the rollback (run twice) restores production's function, grants and owner exactly"

"${P[@]}" -f "$MIG" > /dev/null
[ "$(state)" = "$after" ] || fail "the file did not apply again after the rollback"
ok "the file applies again after the rollback"
echo "ALL PASSED ($pass checks)"
