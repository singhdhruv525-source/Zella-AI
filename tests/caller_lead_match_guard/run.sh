#!/usr/bin/env bash
# sql/zella_caller_lead_match_guard.sql on an ISOLATED copy of production's structure (tests/lib/build_live.sh), never
# production. Test customers and calls only. Checks:
#   - before the migration the behavior test fails (an unrecognized caller changes and links an existing customer);
#   - the migration refuses any isolation level but read committed, applies, and applies again;
#   - the behavior test passes (tests/caller_lead_match_guard/behavior.sql); grants and owner unchanged;
#   - update_caller's database time (AI-12): p95 of 200 calls (half matching an existing customer, half new leads),
#     before and after, both under 800 ms;
#   - the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) refuse a drifted function;
#   - the rollback, run twice through sql/rollback/run.sh, restores production's definition exactly and empties its
#     archive rows; the behavior test then fails again; the migration applies again after the rollback;
#   - on top of PR #235's sql/zella_tool_policy_shared.sql (when this checkout has it, or ZELLA_TPS names it) the
#     migration applies, passes the behavior test and rolls back to that version exactly.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
# #729 (tenant review of 85e6b8d6): this suite runs twice, on today's production (the full sql/MANIFEST, base "today")
# and on production just before #678 (--until zella_message_caller_match, base "before"), the state it was written for.
# A part that needs a file refusing on today's production (stale base, D-258) runs on "before" only and says so (NOTE)
if [ -z "${ZBASE:-}" ]; then
  zrc=0; for zb in today before; do echo "== base: $zb"; ZBASE=$zb bash "$0" "$@" || zrc=1; done; exit $zrc
fi
UNTIL=(); [ "$ZBASE" = before ] && UNTIL=(--until zella_message_caller_match)
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB="zclg_$$"
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_caller_lead_match_guard.sql"; RB="$REPO/sql/rollback/zella_caller_lead_match_guard_rollback.sql"
TEST="$HERE/behavior.sql"
cleanup() { "${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1; }
trap cleanup EXIT
"$REPO/tests/lib/build_live.sh" "$DB" "${UNTIL[@]}" || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1"; }
fp() { q "select md5(pg_get_functiondef('public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure))"; }
acl() { q "select p.proowner::regrole || ' ' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = 'public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure"; }
behavior() { "${P[@]}" -d "$DB" -f "$TEST" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }
FINDING="FAILED: a spoken phone number does not change, annotate or touch the matching customer"
# p95 in ms of update_caller over 200 unrecognized callers: even ones say an existing customer's number, odd ones are new
p95() {
  q "begin;
     insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0e100000-0000-0000-0000-0000000000a1', 'Timing', 'UTC', true, 'active');
     insert into public.customers (business_id, first_name, phone) select '0e100000-0000-0000-0000-0000000000a1', 'Known ' || n, '+1555555' || lpad(n::text, 4, '0') from generate_series(1, 500) n;
     insert into public.calls (business_id, direction, status, from_number, external_call_id)
       select '0e100000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+1555556' || lpad(n::text, 4, '0'), 'timing-call-' || n from generate_series(1, 200) n;
     create temp table t (ms numeric);
     do \$\$ declare n int; t0 timestamptz; begin
       for n in 1..200 loop
         t0 := clock_timestamp();
         perform public.zella_ai_tool('timing-call-' || n, '0e100000-0000-0000-0000-0000000000a1', 'update_caller',
           jsonb_build_object('first_name', 'Caller', 'phone', case when n % 2 = 0 then '+1555555' || lpad(n::text, 4, '0') else '+1555557' || lpad(n::text, 4, '0') end,
                              'preferred_contact_method', 'text'));
         insert into t values (extract(epoch from clock_timestamp() - t0) * 1000);
       end loop; end \$\$;
     select round(percentile_cont(0.95) within group (order by ms)::numeric, 1) from t;
     rollback;" | tail -1
}
before=$(fp); before_acl=$(acl)
[ "$before" = "292cb59edd14074f69b90a74572ac16b" ] && ok "the copy runs production's version" || bad "unexpected starting version $before"
out=$(behavior); [ $? -ne 0 ] && echo "$out" | grep -q "$FINDING" && ok "before: an unrecognized caller changes and links an existing customer (the finding)" || bad "before: behavior test did not fail as expected"
t_before=$(p95)

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -d "$DB" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation check: $out"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d "$DB" -f "$MIG" 2>&1 | tail -3; exit 1; }
after=$(fp)
[ "$after" = "21a2b3204066d002304eb282cdccea10" ] && ok "the function is this file's version" || bad "after: $after"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(acl)" = "$before_acl" ] && ok "grants and owner unchanged ($before_acl)" || bad "grants changed: $(acl)"

out=$(behavior); code=$?
echo "$out" | grep -o 'PASS .*' | sed 's/^/  /'
n=$(echo "$out" | grep -c '^PASS ')
[ $code -eq 0 ] && [ "$n" = "13" ] && ok "after: behavior test passes ($n checks)" || { bad "after: behavior ($n checks)"; echo "$out" | grep -m2 -E 'ERROR|FAILED'; }

t_after=$(p95)
awk -v a="$t_before" -v b="$t_after" 'BEGIN { exit !(a + 0 > 0 && b + 0 > 0 && a < 800 && b < 800) }' \
  && ok "update_caller p95 over 200 calls: ${t_before} ms before, ${t_after} ms after (AI-12: under 800 ms)" || bad "timing: before '$t_before' after '$t_after'"

q "create or replace function public.zella_ai_tool(p_provider_call_id text, p_business_id uuid, p_tool text, p_args jsonb default '{}'::jsonb, p_idempotency_key text default null) returns jsonb language sql security definer set search_path = public as 'select null::jsonb'" > /dev/null
drift=$(fp)
out=$("${P[@]}" -d "$DB" -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drift" ] && ok "the migration refuses a drifted function (VERSION_MISMATCH)" || bad "migration drift: $out"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$drift" ] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: $out"
q "do \$\$ begin execute (select definition from public.zella_function_archive where migration = 'zella_caller_lead_match_guard'); end \$\$" > /dev/null
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies over production's version again" || bad "reapply after drift: $(fp)"

rollback && rollback && ok "the rollback runs twice" || bad "rollback"
[ "$(fp)" = "$before" ] && ok "the rollback restores production's definition exactly" || bad "fingerprint after rollback: $(fp)"
[ "$(acl)" = "$before_acl" ] && ok "grants and owner unchanged after the rollback" || bad "grants after rollback: $(acl)"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_caller_lead_match_guard'")" = "0" ] && ok "the rollback leaves no archive rows" || bad "archive rows left"
out=$(behavior); [ $? -ne 0 ] && echo "$out" | grep -q "$FINDING" && ok "after the rollback the finding is back (behavior test fails)" || bad "after rollback: behavior test did not fail"
"${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"

# on top of PR #235 (sql/zella_tool_policy_shared.sql), which replaces the same function and is built, not applied
TPS=${ZELLA_TPS:-$REPO/sql/zella_tool_policy_shared.sql}
if [ "$ZBASE" = today ]; then echo "NOTE not run on today's production: PR #235's file refuses there (stale base, D-258); it runs on the before base"
elif [ -f "$TPS" ]; then
  rollback
  tps_out=$("${P[@]}" -d "$DB" -f "$TPS" 2>&1); if [ "$(fp)" = "37fffd49bbc55c118fd5afd38aa9d464" ]; then
    "${P[@]}" -d "$DB" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "6de80e5f1af8537c9192fdf2290735e2" ] && ok "applies on top of PR #235's version" || bad "apply on #235: $(fp)"
    out=$(behavior); [ $? -eq 0 ] && ok "behavior test passes on top of PR #235's version" || bad "behavior on #235: $(echo "$out" | grep -m1 FAILED)"
    rollback && [ "$(fp)" = "37fffd49bbc55c118fd5afd38aa9d464" ] && ok "the rollback restores PR #235's version exactly" || bad "rollback on #235: $(fp)"
  else
    bad "PR #235's file did not apply to production's version: now $(fp); $(echo "$tps_out" | grep -m1 -E "ERROR|PATCH_FAILED")"
  fi
else
  echo "SKIP on top of PR #235: $TPS is not in this checkout (set ZELLA_TPS to its file to run it)"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
