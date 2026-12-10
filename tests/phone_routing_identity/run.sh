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
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_phone_routing_identity.sql"; RB="$REPO/sql/rollback/zella_phone_routing_identity_rollback.sql"
# Test databases: run-unique names by default, for the database and the template build_live keeps (never the shared
# zlive). The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are
# tests/lib/name_claim.sh's (#740; this suite's own copy of the claim is gone): a database that already exists is
# refused; a name another run holds is refused, the template's whether or not it exists
# (tests/phone_routing_identity/claim_test.sh); only what this run made is dropped, by its OID; a template passed in
# ZPG_TEMPLATE that already existed is used, never rebuilt or dropped.
ZSFX="$$_$RANDOM"; DB=${DB:-zpri_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpri_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zclaim_build --until zella_phone_routing_identity || { echo "FAIL build"; exit 1; }   # what it made is dropped by its recorded OID
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a build --until an applied file makes no template, so there is none to record
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { echo "FAIL the template's OID was not recorded (or its lookup failed); $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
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

# newest first (backend review of #263): while a trigger or function of sql/zella_released_number_moves.sql (#266) is
# installed, the rollback refuses and changes nothing; here a stand-in function of that name, then a trigger
q "create function public.zella_released_number_guard() returns trigger language plpgsql set search_path = '' as 'begin return new; end'" > /dev/null
held=$(fp)
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT*zella_released_number_moves* ]] && [ "$(fp)" = "$held" ] && ok "the rollback refuses while #266's function is installed, nothing changed" || bad "rollback with #266's function: $out"
q "create trigger zella_released_number_guard before insert on public.business_phone_numbers for each row execute function public.zella_released_number_guard()" > /dev/null
held=$(fp)
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT*zella_released_number_moves* ]] && [ "$(fp)" = "$held" ] && ok "and while its trigger is installed" || bad "rollback with #266's trigger: $out"
q "drop trigger zella_released_number_guard on public.business_phone_numbers; drop function public.zella_released_number_guard()" > /dev/null
rollback && rollback && ok "the rollback runs twice" || bad "rollback"
[ "$(fp)" = "$before" ] && ok "the rollback leaves the table's triggers exactly as before" || bad "fingerprint after rollback: $(fp)"
out=$(behavior); [ $? -ne 0 ] && echo "$out" | grep -q "$FINDING" && ok "after the rollback the finding is back (behavior test fails)" || bad "after rollback: behavior test did not fail"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
