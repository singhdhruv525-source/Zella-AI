#!/usr/bin/env bash
# sql/zella_offer_code_attempts.sql on an ISOLATED copy of production's structure (tests/lib/build_live.sh), never
# production. Test people and offers only. Checks:
#   - before the migration the behavior test fails (a claim with a code is not limited);
#   - the migration refuses any isolation level but read committed, applies, and applies again;
#   - the behavior test passes (tests/security/offer_code_attempts_test.sql);
#   - grants and owners of the two functions are unchanged; nobody but the database owner can call the helper;
#   - two previews of one business at once, with 9 rejections already recorded, never record more than 10 (before the
#     migration both pass the count);
#   - the rollback, run twice through sql/rollback/run.sh, restores production's definitions exactly, drops the helper
#     and empties its archive rows; the behavior test then fails again;
#   - the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) refuse a drifted function;
#   - the migration applies again after the rollback.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zoca_$$_$RANDOM}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_offer_code_attempts.sql"; RB="$REPO/sql/rollback/zella_offer_code_attempts_rollback.sql"
# Test databases (handoff rule 8): a run-unique name; an existing database is refused (build_live would rebuild it); on
# exit only the database this run made is dropped, checked by the OID it had right after it was made.
[[ "$DB" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: database name $DB (lower case letters, digits and _ only)"; exit 1; }
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
[ -z "$(dboid "$DB")" ] || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set DB to a new name)"; exit 1; }
OWN_OID=""
cleanup() {
  local o; o=$(dboid "$DB") || { echo "cleanup: $DB could not be checked; it is kept" >&2; return 0; }
  [ -n "$o" ] || return 0
  [ -n "$OWN_OID" ] || { echo "cleanup: $DB has no recorded OID from this run; it is kept" >&2; return 0; }
  if [ "$o" = "$OWN_OID" ]; then "${P[@]}" -d postgres -c "drop database \"$DB\" with (force)" > /dev/null || echo "cleanup: could not drop $DB" >&2
  else echo "cleanup: $DB is not the database this run made (OID $o, made $OWN_OID); it is kept" >&2; fi
}
trap cleanup EXIT
"$REPO/tests/lib/build_live.sh" "$DB" || { echo "FAIL build"; exit 1; }
OWN_OID=$(dboid "$DB"); [ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
FNS="'public.zella_offer_check_code(uuid,text)'::regprocedure, 'public.zella_offer_claim(uuid,uuid,text,text)'::regprocedure"
fp() { q "select string_agg(md5(pg_get_functiondef(f)), ' ' order by f::text) || ' ' || coalesce(to_regprocedure('public.zella_offer_code_attempt_allowed(uuid)')::text, 'no-helper') from unnest(array[$FNS]) f"; }
acl() { q "select string_agg(p.proowner::regrole || ' ' || coalesce(p.proacl::text, ''), ' | ' order by p.oid::regprocedure::text) from pg_proc p where p.oid in ($FNS)"; }
behavior() { "${P[@]}" -d "$DB" -f "$REPO/tests/security/offer_code_attempts_test.sql" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }
FINDING="FAILED: the eleventh claim with a code is refused"
before=$(fp); before_acl=$(acl)
[ "$before" = "f0d8cf10d922fd242839fecf566b05e4 a41d5ac3b9f97869574860948e97110d no-helper" ] && ok "the copy runs production's versions" || bad "unexpected starting versions $before"

out=$(behavior); [ $? -ne 0 ] && echo "$out" | grep -q "$FINDING" && ok "before: a claim with a code is not limited (the finding)" || bad "before: behavior test did not fail as expected"

# two previews at once: business with 9 rejections in the last hour, both try a wrong code
race() {
  q "delete from public.offer_events where business_id = '0d000000-0000-0000-0000-0000000000a1';
     insert into auth.users (id, email) values ('0d000000-0000-0000-0000-000000000001', 'race@oca-race.test') on conflict do nothing;
     insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0d000000-0000-0000-0000-0000000000a1', 'Race', 'UTC', true, 'active') on conflict do nothing;
     insert into public.business_members (business_id, user_id, role, status) values ('0d000000-0000-0000-0000-0000000000a1', '0d000000-0000-0000-0000-000000000001', 'owner', 'active') on conflict do nothing;
     insert into public.offer_events (business_id, kind, detail) select '0d000000-0000-0000-0000-0000000000a1', 'code_rejected', '{\"reason\":\"not_found\"}' from generate_series(1, 9)" > /dev/null
  local sql="begin; set local role authenticated;
    select set_config('request.jwt.claims', '{\"sub\":\"0d000000-0000-0000-0000-000000000001\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true) is null;
    select public.zella_offer_check_code('0d000000-0000-0000-0000-0000000000a1', 'OCA-RACE-WRONG') ->> 'reason'; select pg_sleep(1.5); commit;"
  # each answer and exit status is kept: a failed request never passes for a refused one (CodeAnt, PR #261)
  local t; t=$(mktemp -d)
  "${P[@]}" -d "$DB" -c "$sql" > "$t/1" 2>&1 & local p1=$!
  holding || echo "the first preview never reached its pause" > "$t/1"
  "${P[@]}" -d "$DB" -c "$sql" > "$t/2" 2>&1; local rc2=$?
  wait $p1; local rc1=$?
  echo "$(q "select count(*) from public.offer_events where business_id = '0d000000-0000-0000-0000-0000000000a1' and kind = 'code_rejected'")|$(grep -E '^[a-z_]+$' "$t/1" | grep -v '^f$' | head -1)|$(grep -E '^[a-z_]+$' "$t/2" | grep -v '^f$' | head -1)|$rc1|$rc2"
  rm -rf "$t"
}
# the first preview is past its count and pausing (pg_sleep) before the second starts
holding() { for _ in $(seq 1 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and state = 'active' and query like '%pg_sleep%' and pid <> pg_backend_pid()")" = "1" ] && return 0; sleep 0.05; done; return 1; }
n=$(race); [ "$n" = "11|not_found|not_found|0|0" ] && ok "before: two previews at once both pass the count (11 rejections recorded)" || bad "before race: $n"

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation check: $out"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d "$DB" -f "$MIG" 2>&1 | tail -3; exit 1; }
after=$(fp)
[ "$after" = "d3cffabad4780d807fe8d6fbb12702e8 194a80a25ba0623e5d2b768bb66044f0 zella_offer_code_attempt_allowed(uuid)" ] && ok "the functions are this file's versions" || bad "after: $after"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(acl)" = "$before_acl" ] && ok "grants and owners of preview and claim unchanged" || bad "grants changed: $(acl)"
h=$(q "select string_agg(r, ',') from unnest(array['public', 'anon', 'authenticated', 'service_role']) r where r <> 'public' and has_function_privilege(r, 'public.zella_offer_code_attempt_allowed(uuid)', 'execute')")
[ -z "$h" ] && ok "anon, authenticated and service_role can't call the helper" || bad "helper callable by: $h"

out=$(behavior); code=$?
echo "$out" | grep -o 'PASS .*' | sed 's/^/  /'
n=$(echo "$out" | grep -c '^PASS ')
[ $code -eq 0 ] && [ "$n" = "19" ] && ok "after: behavior test passes ($n checks)" || { bad "after: behavior ($n checks)"; echo "$out" | grep -m2 -E 'ERROR|FAILED'; }

n=$(race); [ "$n" = "10|not_found|too_many_attempts|0|0" ] && ok "after: two previews at once record at most 10 rejections (the second waits and is refused)" || bad "after race: $n"

# rejections that leave the hour while a preview waits for the business's lock no longer count: the hour is measured
# when the count runs (clock_timestamp), not when the transaction started (CodeAnt, PR #261)
q "insert into auth.users (id, email) values ('0e000000-0000-0000-0000-000000000001', 'hour@oca-race.test') on conflict do nothing;
   insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0e000000-0000-0000-0000-0000000000a1', 'Hour', 'UTC', true, 'active') on conflict do nothing;
   insert into public.business_members (business_id, user_id, role, status) values ('0e000000-0000-0000-0000-0000000000a1', '0e000000-0000-0000-0000-000000000001', 'owner', 'active') on conflict do nothing;
   insert into public.offer_events (business_id, kind, detail, created_at) select '0e000000-0000-0000-0000-0000000000a1', 'code_rejected', '{\"reason\":\"not_found\"}', clock_timestamp() - interval '1 hour' + interval '2 seconds' from generate_series(1, 10)" > /dev/null
"${P[@]}" -d "$DB" -c "begin; select pg_advisory_xact_lock(hashtextextended('zella_offer_code_attempt:0e000000-0000-0000-0000-0000000000a1', 0)); select pg_sleep(4); commit;" > /dev/null 2>&1 & hold=$!
holding || bad "the lock holder never started"
late=$("${P[@]}" -d "$DB" -c "begin; set local role authenticated;
  select set_config('request.jwt.claims', '{\"sub\":\"0e000000-0000-0000-0000-000000000001\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true) is null;
  select public.zella_offer_check_code('0e000000-0000-0000-0000-0000000000a1', 'OCA-HOUR-WRONG') ->> 'reason'; commit;" 2>&1 | grep -E '^[a-z_]+$' | grep -v '^f$' | head -1)
wait $hold
[ "$late" = "not_found" ] && ok "rejections that leave the hour while a preview waits for the lock no longer count" || bad "hour after the wait: $late"

q "create or replace function public.zella_offer_claim(p_business_id uuid, p_offer_id uuid, p_code text, p_idempotency_key text) returns jsonb language sql security definer set search_path = public as 'select null::jsonb'" > /dev/null
drift=$(fp)
out=$("${P[@]}" -d "$DB" -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drift" ] && ok "the migration refuses a drifted function (VERSION_MISMATCH)" || bad "migration drift: $out"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$drift" ] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: $out"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1; q "do \$\$ begin execute (select definition from public.zella_function_archive where migration = 'zella_offer_code_attempts' and signature like 'public.zella_offer_claim%'); end \$\$" > /dev/null
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies over production's version again" || bad "reapply after drift: $(fp)"

rollback && rollback && ok "the rollback runs twice" || bad "rollback"
[ "$(fp)" = "$before" ] && ok "the rollback restores production's definitions exactly and drops the helper" || bad "fingerprint after rollback: $(fp)"
[ "$(acl)" = "$before_acl" ] && ok "grants and owners unchanged after the rollback" || bad "grants after rollback: $(acl)"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_offer_code_attempts'")" = "0" ] && ok "the rollback leaves no archive rows" || bad "archive rows left"
[ "$(q "select count(*) from public.offer_events where business_id = '0d000000-0000-0000-0000-0000000000a1'")" = "10" ] && ok "the rollback keeps the rejection records" || bad "records changed"
out=$(behavior); [ $? -ne 0 ] && echo "$out" | grep -q "$FINDING" && ok "after the rollback the finding is back (behavior test fails)" || bad "after rollback: behavior test did not fail"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
