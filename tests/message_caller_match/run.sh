#!/usr/bin/env bash
# sql/zella_message_caller_match.sql (owner decision D-128) on an ISOLATED copy of production's structure
# (tests/lib/build_live.sh), never production. Made up people and numbers only; nothing calls a provider. Checks:
#   - before the migration the behavior test fails (a customer's number with a wrong name puts the message on them);
#   - the migration refuses any isolation level but read committed, applies, and applies again;
#   - the behavior test passes (tests/message_caller_match/behavior.sql); zella_ai_voice's grants and owner unchanged;
#   - it also applies over PR #235's and the emergency alert email file's versions of zella_ai_voice, and its rollback
#     restores each exactly;
#   - the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) refuse a drifted function;
#   - the rollback, run twice through sql/rollback/run.sh, restores production's definition exactly, drops the new
#     function and empties its archive rows; the behavior test then fails again; the migration applies again.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB="zmcm_$$"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_message_caller_match.sql"; RB="$REPO/sql/rollback/zella_message_caller_match_rollback.sql"
cleanup() { "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1; }
trap cleanup EXIT
# the state just before this file: production's before 7 Dec 2026, now that sql/MANIFEST lists it (applied)
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
fp() { q "select md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure)) || ' ' || (to_regprocedure('public.zella_message_customer(uuid,text,text,text)') is not null)"; }
rd() { q "select md5(pg_get_functiondef('public.zella_resolve_duplicate(uuid,text)'::regprocedure))"; }
acl() { q "select p.proowner::regrole || ' ' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = 'public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure"; }
behavior() { "${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }
FINDING="FAILED: a customer's number with a wrong name doesn't put the message on that customer"
PROD="923639e65151324cdeb431e26367fea1 false"
before=$(fp); before_acl=$(acl); before_rd=$(rd)
[ "$before" = "$PROD" ] && ok "the copy runs production's zella_ai_voice" || bad "unexpected starting version $before"
out=$(behavior); [ $? -ne 0 ] && grep -q "$FINDING" <<< "$out" && ok "before: a customer's number with a wrong name puts the message on them (the finding)" || bad "before: behavior test did not fail as expected"

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation check: $out"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d "$DB" -f "$MIG" 2>&1 | tail -3; exit 1; }
after=$(fp)
[ "$after" = "fa8c14221eccf54a589ad2b1e43dce8f true" ] && ok "zella_ai_voice is this file's edit of production's version" || bad "after: $after"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(acl)" = "$before_acl" ] && ok "grants and owner of zella_ai_voice unchanged ($before_acl)" || bad "grants changed: $(acl)"

out=$(behavior); code=$?
echo "$out" | grep -o 'PASS .*' | sed 's/^/  /'
n=$(echo "$out" | grep -c '^PASS ')
[ $code -eq 0 ] && [ "$n" = "34" ] && ok "after: behavior test passes ($n checks)" || { bad "after: behavior ($n checks)"; echo "$out" | grep -m2 -E 'ERROR|FAILED'; }

# drift is refused by the migration and the rollback
q "create or replace function public.zella_message_customer(p_business_id uuid, p_caller_id text, p_phone text, p_name text) returns uuid language sql security definer set search_path = '' as 'select null::uuid'" > /dev/null
drift=$(fp); dmd5=$(q "select md5(pg_get_functiondef('public.zella_message_customer(uuid,text,text,text)'::regprocedure))")
out=$("${P[@]}" -d "$DB" -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "the migration refuses a drifted function (VERSION_MISMATCH)" || bad "migration drift: $out"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$drift" ] && [ "$(q "select md5(pg_get_functiondef('public.zella_message_customer(uuid,text,text,text)'::regprocedure))")" = "$dmd5" ] \
  && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: $out"
q "drop function public.zella_message_customer(uuid, text, text, text)" > /dev/null
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again over the removed drift" || bad "reapply after drift: $(fp)"

rollback && rollback && ok "the rollback runs twice" || bad "rollback"
[ "$(fp)" = "$before" ] && ok "the rollback restores production's zella_ai_voice exactly and drops the new function" || bad "fingerprint after rollback: $(fp)"
[ "$(rd)" = "$before_rd" ] && ok "the rollback restores production's zella_resolve_duplicate exactly" || bad "zella_resolve_duplicate after rollback: $(rd)"
[ "$(acl)" = "$before_acl" ] && ok "grants and owner unchanged after the rollback" || bad "grants after rollback: $(acl)"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_message_caller_match'")" = "0" ] && ok "the rollback leaves no archive rows" || bad "archive rows left"
out=$(behavior); [ $? -ne 0 ] && grep -q "$FINDING" <<< "$out" && ok "after the rollback the finding is back (behavior test fails)" || bad "after rollback: behavior test did not fail"

# the pending versions on main: PR #235's, then the emergency alert email file's
for step in zella_tool_policy_shared zella_emergency_alert_email; do
  "${P[@]}" -d "$DB" -f "$REPO/sql/$step.sql" > /dev/null 2>&1 || { bad "could not apply $step"; continue; }
  base=$(fp)
  "${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" != "$base" ] && [ "$(behavior | grep -c '^PASS ')" = "34" ] \
    && ok "applies over $step's version and the behavior test passes" || bad "over $step: $(fp)"
  rollback && [ "$(fp)" = "$base" ] && ok "the rollback restores $step's version exactly" || bad "rollback over $step: $(fp)"
done
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"

# two writers of one number's callback at the same moment (CodeAnt P2 on #678): a staff callback for the customer is
# being written while a message that fails the match comes in; the message waits for it and never rewrites it
"${P[@]}" -d "$DB" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0a200000-0000-0000-0000-0000000000a1', 'Race', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, last_name, phone) values ('0a200000-0000-0000-0000-0000000000c1', '0a200000-0000-0000-0000-0000000000a1', 'Eve', 'Stone', '+15555550481');
  insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values ('0a200000-0000-0000-0000-0000000000d1', '0a200000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550489', 'race-call-1')" > /dev/null
{ echo "begin;"; for rs in requested after_hours; do echo "select public.zella_create_callback('0a200000-0000-0000-0000-0000000000a1', '+15555550481', '$rs', 'normal', 'Eve: verified callback', null, '0a200000-0000-0000-0000-0000000000c1', null, null, 'staff', null);"; done
  echo "select pg_sleep(2); commit;"; } | "${P[@]}" -d "$DB" -f - > /dev/null 2>&1 &
holder=$!
for _ in $(seq 50); do [ "$(q "select count(*) from pg_stat_activity where datname = '$DB' and query like '%pg_sleep(2)%' and state = 'active' and pid <> pg_backend_pid()")" = 1 ] && break; sleep 0.1; done
q "select public.zella_ai_voice('race-call-1', '0a200000-0000-0000-0000-0000000000a1', 'message', '{\"message\": \"Rewrite it\", \"name\": \"Not Eve\", \"phone\": \"+15555550481\"}')" > /dev/null 2>&1
wait $holder
got=$(q "select count(*) || ':' || bool_and(summary = 'Eve: verified callback' and customer_id = '0a200000-0000-0000-0000-0000000000c1' and call_id is null)
  from public.callbacks where business_id = '0a200000-0000-0000-0000-0000000000a1'")
[ "$got" = "2:true" ] && ok "a message racing a verified callback's writer never rewrites it" || bad "race: $got"
# two unknown callers for one number nobody has, the later transaction writing its callback first (senior review on
# #678): the earlier one's message waits for that callback and never rewrites it
{ echo "begin; select now(); select pg_sleep(1);"
  echo "select public.zella_ai_voice('race-call-1', '0a200000-0000-0000-0000-0000000000a1', 'message', '{\"message\": \"Second unknown\", \"name\": \"Some One\", \"phone\": \"+15555550482\"}');"
  echo "commit;"; } | "${P[@]}" -d "$DB" -f - > /dev/null 2>&1 &
early=$!
sleep 0.3
{ echo "begin;"; for rs in requested after_hours; do echo "select public.zella_create_callback('0a200000-0000-0000-0000-0000000000a1', '+15555550482', '$rs', 'normal', 'First unknown caller', null, null, null, null, 'ai', null);"; done
  echo "select pg_sleep(2); commit;"; } | "${P[@]}" -d "$DB" -f - > /dev/null 2>&1
wait $early
got=$(q "select count(*) || ':' || bool_and(summary = 'First unknown caller' and customer_id is null and call_id is null)
  from public.callbacks where business_id = '0a200000-0000-0000-0000-0000000000a1' and contact_number = '+15555550482'")
[ "$got" = "2:true" ] && ok "an earlier-started unknown caller never rewrites a later unknown caller's callback" || bad "unknown race: $got"
# today's production (the full sql/MANIFEST: this file applied on 7 Dec 2026, with its exact-text fix, then #725 and #727):
# zella_message_customer is this file's; zella_resolve_duplicate is sql/zella_merge_keeps_opt_out.sql's edit of this file's
# (#728, applied 23 Dec 2026, from da85e9e8c0192121b255377403b98609); zella_ai_voice is #725's edit of this file's, whose
# behavior is tests/callback_customer's (cases 16 and 16b change there, as the owner decided)
NOW="${DB}_now"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$NOW" || exit 1
if "$REPO/tests/lib/build_live.sh" "$NOW" > /dev/null; then
  got=$("${P[@]}" -d "$NOW" -c "select md5(pg_get_functiondef('public.zella_message_customer(uuid,text,text,text)'::regprocedure)) || ' ' || md5(pg_get_functiondef('public.zella_resolve_duplicate(uuid,text)'::regprocedure))")
  [ "$got" = "a5303149351791ef979a5895888dbe67 28b330c6463828d23e237c28ce739145" ] && ok "on today's production (the full manifest) zella_message_customer is this file's, and zella_resolve_duplicate #728's edit of it" || bad "on today's production: $got"
else bad "build of today's production"; fi
"${P[@]}" -d postgres -c "drop database if exists $NOW" > /dev/null 2>&1
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
