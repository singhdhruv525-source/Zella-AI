#!/usr/bin/env bash
# Zella Voice: sql/zella_export_file_purge.sql on the isolated build of production's schema (QA-1; never production). The
# flow (flow.sql) fails before the file (QA-3) and passes after it. The rollback removes everything the file added and
# runs twice; the guards refuse another definition and any isolation level but read committed. One database per run,
# dropped by exact name at the end. The worker side is tested by web/supabase/functions/business-export/purge_test.ts.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_export_purge_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
# this run drops its database at the end: never one that exists already (another test's template such as zlive)
[ -z "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$DB'")" ] \
  || { echo "REFUSED: database $DB already exists; set ZER_DB to a new name (this run drops its database at the end)" >&2; exit 1; }
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
MIG="$REPO/sql/zella_export_file_purge.sql"; RB="$REPO/sql/rollback/zella_export_file_purge_rollback.sql"; FLOW="$REPO/tests/export_file_purge/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
added() { q -c "select (to_regclass('public.export_file_purges') is not null)::int + (to_regprocedure('public.zella_export_files_purge_claim(integer)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_result(uuid,uuid,boolean,text)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_dispatch(uuid,uuid)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_hold_alert()') is not null)::int
                + (select count(*) from pg_trigger where tgname = 'zella_export_files_purge_hold_alert')
                + (select count(*) from public.platform_settings where key = 'export_file_purge_live')"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'zella_export_files_purge%'"; }
WANT="d3b5eb8bcc320a07b152a2ae4b78950f df174344c35a0ec7209cec56cfe29de7 143f23365396b5f13a74d8e702e280be 8cdd814285fa1a4884375a68292c4a79"
CASES="$REPO/tests/export_file_purge/review_cases.sql"

bash "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { bad "build"; exit 1; }
out=$(q -f "$FLOW" 2>&1); [ $? -ne 0 ] && [ "$(added)" = 0 ] && ok "without the file the flow fails" || bad "flow before the file: $out"
q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "applies, and again" || bad "apply"
[ "$(md5s)" = "$WANT" ] && ok "functions at this file's versions" || bad "md5 $(md5s)"
[ "$(q -c "select value from public.platform_settings where key = 'export_file_purge_live'")" = false ] && ok "the switch is added off" || bad "switch"
out=$(q -f "$CASES" 2>&1) && ok "a deleted business's exports still purged; a hold placed after the claim wins (held), after 'go' alerts; abandoned claims count as failures, partial batches don't" || bad "review cases: $out"
out=$(q -f "$FLOW" 2>&1) && ok "expired, failed and erased exports' files go through the queue; batch limit, legal holds, retries, alert, audit; another export's or business's files never handed out; server only" || bad "flow: $out"
q -c "update public.platform_settings set value = 'true' where key = 'export_file_purge_live'" > /dev/null
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(added)" = 7 ]] && ok "the rollback refuses while the switch is on" || bad "rollback while on: $out"
q -c "update public.platform_settings set value = 'false' where key = 'export_file_purge_live'" > /dev/null
q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && [ "$(added)" = 0 ] && ok "rolls back everything it added, and again" || bad "rollback"
q -f "$MIG" > /dev/null && [ "$(md5s)" = "$WANT" ] && ok "applies again after the rollback" || bad "reapply"
q -f "$RB" > /dev/null
q -c "create function public.zella_export_files_purge_claim(p_limit integer default 20) returns jsonb language sql as \$f\$ select '{}'::jsonb \$f\$" > /dev/null
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q -c "select to_regclass('public.export_file_purges') is null")" = t ] && ok "another definition is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
q -c "drop function public.zella_export_files_purge_claim(integer)" > /dev/null
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "export_file_purge: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
