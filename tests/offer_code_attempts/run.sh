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
DB="zoca_$$"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_offer_code_attempts.sql"; RB="$REPO/sql/rollback/zella_offer_code_attempts_rollback.sql"
cleanup() { "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1; }
trap cleanup EXIT
"$REPO/tests/lib/build_live.sh" "$DB" || { echo "FAIL build"; exit 1; }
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
  "${P[@]}" -d "$DB" -c "$sql" > /dev/null 2>&1 & local p1=$!
  sleep 0.3
  "${P[@]}" -d "$DB" -c "$sql" > /dev/null 2>&1; wait $p1
  q "select count(*) from public.offer_events where business_id = '0d000000-0000-0000-0000-0000000000a1' and kind = 'code_rejected'"
}
n=$(race); [ "$n" = "11" ] && ok "before: two previews at once both pass the count (11 rejections recorded)" || bad "before race: $n"

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation check: $out"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d "$DB" -f "$MIG" 2>&1 | tail -3; exit 1; }
after=$(fp)
[ "$after" = "d3cffabad4780d807fe8d6fbb12702e8 80edcfc0813925121b5144a3981dd83c zella_offer_code_attempt_allowed(uuid)" ] && ok "the functions are this file's versions" || bad "after: $after"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(acl)" = "$before_acl" ] && ok "grants and owners of preview and claim unchanged" || bad "grants changed: $(acl)"
h=$(q "select string_agg(r, ',') from unnest(array['public', 'anon', 'authenticated', 'service_role']) r where r <> 'public' and has_function_privilege(r, 'public.zella_offer_code_attempt_allowed(uuid)', 'execute')")
[ -z "$h" ] && ok "anon, authenticated and service_role can't call the helper" || bad "helper callable by: $h"

out=$(behavior); code=$?
echo "$out" | grep -o 'PASS .*' | sed 's/^/  /'
n=$(echo "$out" | grep -c '^PASS ')
[ $code -eq 0 ] && [ "$n" = "15" ] && ok "after: behavior test passes ($n checks)" || { bad "after: behavior ($n checks)"; echo "$out" | grep -m2 -E 'ERROR|FAILED'; }

n=$(race); [ "$n" = "10" ] && ok "after: two previews at once record at most 10 rejections (the second waits and is refused)" || bad "after race: $n"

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
