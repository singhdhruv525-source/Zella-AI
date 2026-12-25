#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_other_refs on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (the earlier follow ups). The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
# changed function exactly (definition, owner, grants). Run-unique database and template names, claimed for the whole
# run; only what the run made is dropped, by its OID.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_or_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_or_tpl_$$_$RANDOM}
# a ZER_DB naming a database that already exists (another test's template such as zlive, or anyone's data) is refused
# by the claim below before anything is built or dropped
# Test database names claimed for the whole run: tests/lib/name_claim.sh (#740, on main; this suite's inline copy is
# gone). The isolation check first; a name another run holds is refused; only what this run made is dropped, by its OID.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_other_refs.sql"
RB="$REPO/sql/rollback/zella_erase_customer_other_refs_rollback.sql"
FLOW="$REPO/tests/erase_customer_other_refs/flow.sql"
EVERYTHING="$REPO/tests/erase_customer_everything/flow.sql"
# production already has #680, #684, #686, #215, #223 and #283 (sql/MANIFEST): only the earlier follow ups go first (23 Dec 2026)
STACK="sql/zella_erase_customer_call_metadata.sql sql/zella_erase_customer_export_copies.sql sql/zella_erase_customer_unkeyed_copies.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_relationship_save', 'zella_create_charge', 'zella_recurring_save', 'zella_consent_record', 'zella_recurring_generate', 'zella_refuse_erased_customer', 'zella_set_charge_status', 'zella_charge_payment_write', 'zella_relationship_revoke', 'zella_consent_revoke') order by p.proname" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records')" \
  || zclaim_fail "the functions' md5s could not be read"; }

# the late writers (D-232): zella_create_charge, zella_recurring_save, zella_relationship_save and the helper, by name
writers() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_consent_record', 'zella_create_charge', 'zella_recurring_generate', 'zella_recurring_save', 'zella_relationship_save', 'zella_refuse_erased_customer')" \
  || zclaim_fail "the writers' md5s could not be read"; }
# the other writers of those families (the review fix): the customer first, an erased customer's free text thrown away
texts() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_charge_payment_write', 'zella_consent_revoke', 'zella_relationship_revoke', 'zella_set_charge_status')" \
  || zclaim_fail "the other writers' md5s could not be read"; }
TEXTS_AFTER="a1e4c0fe2fab9aba848d431f29ed16c1 2ffc0995ab2937505acacbe4747985b9 ff1010768746848ee35b67219975c1df a7330a701e5cec7d0b1e6aa96b3bbbf3"
LATE_TEXT="$REPO/tests/erase_customer_other_refs/late_text.sql"
WRITERS_AFTER="0ed39fc2dd516700e2ca24dd97ccf8d8 fd5428a3a409e6fc776f605428c58e13 351e8a982c1608b9e24e2acdfb45a682 870e5bcf42307ad620c5657ede7d1f36 a676d2e574633fd259d8eb937e307187 ec3bdba957628561669d70a175211bd5"

# label | the applied file whose state just before it is built (empty: production now) | md5 of zella_erase_customer and
# zella_erase_customer_records after this file
# The two earlier states: zella_erase_customer before #728 (sql/zella_merge_keeps_opt_out.sql; a278daab), and production
# before #255 (sql/zella_staff_own_work.sql), which came before #728, so it has a278daab too. Until 25 Dec 2026 they
# were made by running those files' rollbacks on production now; the files applied on 25 Dec 2026 replaced
# zella_merge_customers and zella_complete_task, which those rollbacks check, so both refuse now (ROLLBACK_DRIFT).
# Each case is built as production just before the file instead (tests/lib/build_live.sh --until).
cases=(
  "production||e41f3d8ba1385e7e376ba2392f088f36 71910c4dab40284f1dbbcc2f47b99831"
  "before #728|zella_merge_keeps_opt_out|a278daabcdd89449c3eacaff4f68accf 71910c4dab40284f1dbbcc2f47b99831"
  "before zella_staff_own_work|zella_staff_own_work|a278daabcdd89449c3eacaff4f68accf 71910c4dab40284f1dbbcc2f47b99831"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label state want <<< "$c"; want=$(echo $want)
  zclaim_build ${state:+--until "$state"} > /dev/null || { bad "$label: build"; continue; }
  for f in $STACK; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the flow fails" || bad "$label: flow before the file: $out"
  out=$(q -f "$LATE_TEXT" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file a payment note or revoke reason is written for an erased customer" || bad "$label: late text before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(md5s)" = "$want" ] && ok "$label: new versions $want" || bad "$label: md5 $(md5s)"
  [ "$(writers)" = "$WRITERS_AFTER" ] && ok "$label: the late writers refuse an erased customer (D-232): $WRITERS_AFTER" || bad "$label: writers $(writers)"
  [ "$(q -c "select bool_or(has_function_privilege(r, 'public.zella_refuse_erased_customer(uuid,uuid[],uuid[])', 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r")" = f ] && ok "$label: nobody but its owner can call zella_refuse_erased_customer" || bad "$label: helper grants"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: other customers' links to the erased customer end (approver, record links, relationship revoked), their own data unchanged; consent given stays; other business untouched; staff refused" || bad "$label: flow: $out"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  [ "$(texts)" = "$TEXTS_AFTER" ] && ok "$label: the other writers take the customer first and drop an erased customer's free text: $TEXTS_AFTER" || bad "$label: other writers $(texts)"
  out=$(q -f "$LATE_TEXT" 2>&1) && ok "$label: after the erasure a payment is still recorded, a status still changes, a relationship and a consent can still be revoked, with no note or reason kept; the neighbour's kept" || bad "$label: late text: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly" || bad "$label: rollback drift"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# a writer racing the erasure, or coming after it, never links the erased customer again (race.sh, D-232)
zclaim_build > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null; done && q -f "$MIG" > /dev/null || bad "build for the race"
out=$(bash "$REPO/tests/erase_customer_other_refs/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "zella_relationship_save, zella_create_charge and zella_recurring_save wait for an erasure under way, then refuse the erased customer or their record with CUSTOMER_ERASED (and after it); another customer is still served" || bad "race: $out"
out=$(bash "$REPO/tests/erase_customer_other_refs/pay_race.sh" "$DB" 2>&1); [ "$out" = PAY_RACE_OK ] && ok "a payment recorded while the erasure runs waits for it (the customer first), is kept, and loses its note" || bad "pay race: $out"
# customers were erased (the races above): the rollback refuses, since it would put back the unfenced writers (D-232)
before=$(snapshot); n=$(q -c "select count(distinct entity_id) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased'")
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED: $n customer(s) were erased"* && "$n" -gt 0 && "$(snapshot)" == "$before" ]] \
  && ok "with $n customer(s) erased, the rollback refuses (ROLLBACK_BLOCKED, naming the count), nothing changes" || bad "rollback while erased: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out")"

# guards: without the files it stacks on, on an unknown version and outside read committed, nothing changes
zclaim_build > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without the files it stacks on (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
q -c "create or replace function public.zella_erase_customer(p_business_id uuid, p_customer_id uuid) returns text language sql as \$f\$ select 'other version' \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
# a late writer at an unknown version is refused too, and so is its rollback
zclaim_build > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null; done || bad "build for the writer guards"
q -c "create or replace function public.zella_recurring_save(p_business_id uuid, p_id uuid, p_plan jsonb) returns uuid language sql as \$f\$ select null::uuid \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "a late writer at an unknown version is refused (VERSION_MISMATCH), nothing changes" || bad "writer guard: $out"
zclaim_build > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null; done || bad "build for the writer rollback guard"
q -f "$MIG" > /dev/null || bad "apply for the writer rollback guard"
q -c "create or replace function public.zella_recurring_save(p_business_id uuid, p_id uuid, p_plan jsonb) returns uuid language sql as \$f\$ select null::uuid \$f\$" > /dev/null
before=$(snapshot)
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses a late writer changed since (ROLLBACK_DRIFT), nothing changes" || bad "writer rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_other_refs: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
