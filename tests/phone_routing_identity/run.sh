#!/usr/bin/env bash
# sql/zella_phone_routing_identity.sql on an ISOLATED copy of production's structure (tests/lib/build_live.sh), never
# production. Test numbers only (+1555555xxxx, vapi-test-*). Checks:
#   - before the migration the behavior test fails (a registered number is changed in place);
#   - the migration refuses any isolation level but read committed, applies, and applies again;
#   - the behavior test passes (tests/phone_routing_identity/behavior.sql); nobody but the database owner can call the
#     trigger function;
#   - the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) refuse a drifted function;
#   - the rollback, run twice through sql/rollback/run.sh, removes the trigger and function and leaves the structure as
#     before; the behavior test then fails again; the migration applies again after the rollback.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB="zpri_$$"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_phone_routing_identity.sql"; RB="$REPO/sql/rollback/zella_phone_routing_identity_rollback.sql"
cleanup() { "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1; }
trap cleanup EXIT
"$REPO/tests/lib/build_live.sh" "$DB" || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
# the table's triggers and the guard function, as one fingerprint
fp() { q "select coalesce(string_agg(tgname || ':' || md5(pg_get_triggerdef(oid)) || ':' || tgenabled::text, ',' order by tgname), '') || '|' ||
            coalesce((select md5(pg_get_functiondef(p.oid)) from pg_proc p where p.oid = to_regprocedure('public.zella_phone_routing_identity_guard()')), 'none')
          from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and not tgisinternal"; }
behavior() { "${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }
FINDING="FAILED: a registered number can't be changed in place"
before=$(fp)
[[ "$before" == *"|none" && "$before" == *zella_phone_capacity_trg* ]] && ok "the copy has no guard yet" || bad "unexpected start: $before"
out=$(behavior); [ $? -ne 0 ] && echo "$out" | grep -q "$FINDING" && ok "before: a registered number is changed in place (the finding)" || bad "before: behavior test did not fail as expected"

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation check: $out"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d "$DB" -f "$MIG" 2>&1 | tail -3; exit 1; }
after=$(fp)
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
h=$(q "select string_agg(r, ',') from unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.zella_phone_routing_identity_guard()', 'execute')")
[ -z "$h" ] && ok "anon, authenticated and service_role can't call the trigger function" || bad "callable by: $h"

out=$(behavior); code=$?
echo "$out" | grep -o 'PASS .*' | sed 's/^/  /'
n=$(echo "$out" | grep -c '^PASS ')
[ $code -eq 0 ] && [ "$n" = "11" ] && ok "after: behavior test passes ($n checks)" || { bad "after: behavior ($n checks)"; echo "$out" | grep -m2 -E 'ERROR|FAILED'; }

q "create or replace function public.zella_phone_routing_identity_guard() returns trigger language plpgsql set search_path = '' as 'begin return new; end'" > /dev/null
drift=$(fp)
out=$("${P[@]}" -d "$DB" -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drift" ] && ok "the migration refuses a drifted function (VERSION_MISMATCH)" || bad "migration drift: $out"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$drift" ] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: $out"
q "drop function public.zella_phone_routing_identity_guard() cascade" > /dev/null 2>&1
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again over the removed drift" || bad "reapply after drift: $(fp)"

rollback && rollback && ok "the rollback runs twice" || bad "rollback"
[ "$(fp)" = "$before" ] && ok "the rollback leaves the table's triggers exactly as before" || bad "fingerprint after rollback: $(fp)"
out=$(behavior); [ $? -ne 0 ] && echo "$out" | grep -q "$FINDING" && ok "after the rollback the finding is back (behavior test fails)" || bad "after rollback: behavior test did not fail"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
