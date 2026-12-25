#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_call_metadata on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (PR #680, #684, #686 and the earlier follow ups), on production's version of
# zella_erase_customer and on main's pending #215, #223 and both. The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
# changed function exactly (definition, owner, grants). late.sql and late_race.sh check D-232 (late details for an
# erased customer are thrown away), with the erased customer's row taking no new personal detail. link_race.sh (erasure
# first): a report for an unlinked call, a lead form and a callback request from the customer's number bring nothing
# back. unlinked.sql: the customer's calls not linked to anyone yet (CodeAnt on #690). With calls or customers erased, the rollback refuses (ROLLBACK_BLOCKED); rollback_race.sh: a rollback during an
# erasure waits for it and then refuses. deadlock_race.sh: zella_record_call_status, zella_record_call_result and
# zella_record_callback_attempt take the customer before their row, so they never deadlock with an erasure. Production has #728 and #255 since 23 Dec 2026; the two "before" cases are production just before each (tests/lib/build_live.sh --until). Run-unique database and
# template names, claimed for the whole run (#740's name claim, inline); only what the run made is dropped, by its OID.
# claim_test.sh: the run when its name claim session is lost.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_cm_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_cm_tpl_$$_$RANDOM}
# Test database names claimed for the whole run: tests/lib/name_claim.sh (#740, on main; this suite's inline copy is
# gone). The isolation check first; a name another run holds is refused; only what this run made is dropped, by its OID.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_call_metadata.sql"
RB="$REPO/sql/rollback/zella_erase_customer_call_metadata_rollback.sql"
FLOW="$REPO/tests/erase_customer_call_metadata/flow.sql"
LATE="$REPO/tests/erase_customer_call_metadata/late.sql"
UNLINKED="$REPO/tests/erase_customer_call_metadata/unlinked.sql"
EVERYTHING="$REPO/tests/erase_customer_everything/flow.sql"
# the files it stacks on (#680, #684, #686, #215 and #223) are applied now (sql/MANIFEST), so the isolated build is
# production as it is and nothing is applied first (20 Dec 2026)
STACK=""
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
FNS="'zella_calls_to_callbacks', 'zella_erase_customer', 'zella_erase_customer_records', 'zella_erased_caller_call', 'zella_erased_customer_row_guard', 'zella_reconcile_call', 'zella_record_call_result', 'zella_record_call_status', 'zella_record_callback_attempt', 'zella_record_inbound_call'"
# a fingerprint that could not be read fails the run (never two empty reads compared as equal)
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ($FNS) order by p.proname" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ($FNS)" \
  || zclaim_fail "the functions' md5s could not be read"; }
# this file's versions of the provider's late writers (the D-232 fence), in name order
# (after the row guard, 06fdfebae78fa20940d6a49ce9456dca, which sorts before them; zella_record_callback_attempt's
# production version 185f5390 included, so the rollback's exact restore of it is checked too: CodeAnt nitpick)
LATE_FNS="b188342a8635a6d9e7cc4b7d57c4dba0 06fdfebae78fa20940d6a49ce9456dca fa9f2c5699c94097e99d7248fcabc597 2f7018102c0a774db771a2d8d8251b77 d07bd224b324fdecdced7b4e9900cfaa 185f5390b7c2d9fa511f3dac921ab033 2144976c457f15ce64e1fe3c232252c9 d6eb6d396e2a2eda31ece25ec75a4afe"

# label | the applied file whose state just before it is built (empty: production now) | md5 of zella_calls_to_callbacks,
# zella_erase_customer and zella_erase_customer_records after this file, then the late writers ($LATE_FNS) and last the
# older zella_record_inbound_call this file leaves alone
# The two earlier states are the versions this file accepts besides production's: zella_erase_customer before #728
# (sql/zella_merge_keeps_opt_out.sql; a278daab after this file) and zella_record_callback_attempt before #255
# (sql/zella_staff_own_work.sql; 6f57d470, left as found). Until 25 Dec 2026 they were made by running those files'
# rollbacks on production now. The files applied on 25 Dec 2026 replaced zella_merge_customers and zella_complete_task,
# which those rollbacks check, so both now refuse (ROLLBACK_DRIFT) and production can't get there that way. Each case is
# built as production just before the file instead (tests/lib/build_live.sh --until), the state the version was in.
# #255 came before #728 (sql/MANIFEST), so the state before #255 has neither: its zella_erase_customer is a278daab too.
cases=(
  "production||7f15a855c55014d118e7e876d9affd21 e41f3d8ba1385e7e376ba2392f088f36 3b7350fa6dfc29742a76b5de62c8a3f1 $LATE_FNS"
  "before #728|zella_merge_keeps_opt_out|7f15a855c55014d118e7e876d9affd21 a278daabcdd89449c3eacaff4f68accf 3b7350fa6dfc29742a76b5de62c8a3f1 $LATE_FNS"
  "before zella_staff_own_work|zella_staff_own_work|7f15a855c55014d118e7e876d9affd21 a278daabcdd89449c3eacaff4f68accf 3b7350fa6dfc29742a76b5de62c8a3f1 ${LATE_FNS/185f5390b7c2d9fa511f3dac921ab033/6f57d47079afe2ebfaf38ad7f64c8ee0}"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label state want <<< "$c"; want=$(echo $want)
  { zclaim_check; zclaim_build ${state:+--until "$state"} > /dev/null; } || { bad "$label: build"; continue; }
  for f in $STACK; do
    q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"
  done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the flow fails" || bad "$label: flow before the file: $out"
  out=$(q -f "$LATE" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file a late report writes back onto an erased call (D-232)" || bad "$label: late before the file: $out"
  out=$(q -f "$UNLINKED" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file a late event on an unlinked call calls the erased customer back" || bad "$label: unlinked before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(md5s)" = "$want" ] && ok "$label: new versions $want" || bad "$label: md5 $(md5s)"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: calls.metadata keeps only the trigger keys; no second charge, no missed-call flag, no new callback; other customer and business untouched" || bad "$label: flow: $out"
  out=$(q -f "$LATE" 2>&1) && ok "$label: a late status event, report, reconciliation or callback result for an erased customer writes nothing; their open callbacks are closed; a neighbour's still get theirs (D-232)" || bad "$label: late: $out"
  out=$(q -f "$UNLINKED" 2>&1) && ok "$label: a call not linked to anyone from the erased customer's number is erased and marked too: no late event, clean up or charge brings it back; a shared number, a finished call and another business's stay; a new call is a new caller's" || bad "$label: unlinked: $out"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly" || bad "$label: rollback drift"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# a report that arrives while the erasure runs waits for it and is thrown away (late_race.sh)
{ zclaim_check; zclaim_build > /dev/null; } && for f in $STACK sql/zella_erase_customer_call_metadata.sql; do q -f "$REPO/$f" > /dev/null; done || bad "build for the race"
# the rollback never runs while an erasure that will mark its customer's calls is in flight (rollback_race.sh): first,
# while no call is erased under the file yet
out=$(bash "$REPO/tests/erase_customer_call_metadata/rollback_race.sh" "$DB" 2>&1); [ "$out" = RB_RACE_OK ] && ok "a rollback that comes while an erasure holds its customer waits for it, then refuses (ROLLBACK_BLOCKED)" || bad "rollback race: $out"
out=$(bash "$REPO/tests/erase_customer_call_metadata/late_race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "a report arriving during the erasure waits for it and writes nothing (D-232)" || bad "late race: $out"
for c in 404 500 not_ended ended; do
  out=$(bash "$REPO/tests/erase_customer_call_metadata/late_race.sh" "$DB" $c 2>&1); [ "$out" = RACE_OK ] && ok "reconciliation that read the call before the erasure, with the provider's answer ($c), waits for it and writes nothing" || bad "reconciliation race: $out"
done
out=$(bash "$REPO/tests/erase_customer_call_metadata/callback_race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "a callback result arriving during the erasure waits for it and writes nothing; the callback is closed (D-232)" || bad "callback race: $out"
# erasure first: a report for a call not yet linked to anyone, a lead form and a callback request, each from the
# customer's number while the erasure runs (link_race.sh): nothing about the customer comes back
# a voice-path writer that meets an erasure waits for it instead of deadlocking (deadlock_race.sh: the erasure is held
# just after its customer lock, then the real writer runs; found by review)
for c in status ustatus ureport cbresult cbattempt; do
  out=$(bash "$REPO/tests/erase_customer_call_metadata/deadlock_race.sh" "$DB" $c 2>&1); [ "$out" = DL_RACE_OK ] \
    && ok "deadlock race ($c): the writer takes the customer first, waits for the erasure, no deadlock, nothing written for the erased customer" || bad "deadlock race ($c): $out"
done
for c in call call_new status status_new; do
  out=$(bash "$REPO/tests/erase_customer_call_metadata/link_race.sh" "$DB" $c 2>&1); [ "$out" = LINK_RACE_OK ] && ok "link race ($c): an event for an unlinked call from the customer's number during the erasure waits and is thrown away, and so is the next: no number, words, callback or lead" || bad "link race ($c): $out"
done
out=$(bash "$REPO/tests/erase_customer_call_metadata/link_race.sh" "$DB" lead 2>&1); [ "$out" = LINK_RACE_OK ] && ok "a lead form matching the customer during the erasure waits, then is refused (CUSTOMER_ERASED); its note never reaches the erased row" || bad "link race (lead): $out"
out=$(bash "$REPO/tests/erase_customer_call_metadata/link_race.sh" "$DB" callback 2>&1); [ "$out" = LINK_RACE_OK ] && ok "a callback request matching the customer during the erasure waits, then is refused (CUSTOMER_ERASED); nothing kept" || bad "link race (callback): $out"
# calls were erased under the file (the races above): the rollback refuses, since it would put back the late writers
# that ignore the erased mark, and a late report could write the caller's details back (CodeAnt on #690); nothing changes
before=$(snapshot); n=$(q -c "select count(*) from public.calls where metadata ->> 'erased' = 'true'")
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED: $n erased call(s)"* && "$n" -gt 0 && "$(snapshot)" == "$before" ]] \
  && ok "with $n erased call(s), the rollback refuses (ROLLBACK_BLOCKED, naming the count), nothing changes" || bad "rollback while erased calls exist ($n): $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out")"

# an erased customer with no call: the rollback still refuses (the row guard keeps a lead form's note off the erased row;
# the count is the server's 'customer_erased' audit records), nothing changes
{ zclaim_check; zclaim_build > /dev/null; } && for f in $STACK sql/zella_erase_customer_call_metadata.sql; do q -f "$REPO/$f" > /dev/null; done || bad "build for the callless erasure"
q > /dev/null <<'SQL' || bad "callless erasure setup"
do $$ declare biz uuid; o uuid := gen_random_uuid(); t uuid; begin
  insert into auth.users (id, email, email_confirmed_at) values (o, 'cm-nocall-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'No call erasure', id, true from public.industries where launch_state = 'launched' order by slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'NOCALLSECRET', '+15555550188') returning id into t;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, t);
end $$;
SQL
before=$(snapshot); out=$(q -f "$RB" 2>&1)
[[ "$out" == *"ROLLBACK_BLOCKED: 0 erased call(s) and 1 erased customer(s)"* && "$(snapshot)" == "$before" ]] \
  && ok "with an erased customer and no erased call, the rollback refuses (ROLLBACK_BLOCKED), nothing changes" || bad "rollback with an erased customer only: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out")"

# guards: without the files it stacks on, on an unknown version and outside read committed, nothing changes
{ zclaim_check; zclaim_build --until zella_erase_customer_everything > /dev/null; } || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without the files it stacks on (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_call_metadata: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
