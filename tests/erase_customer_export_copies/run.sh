#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_export_copies on the isolated build of production's schema (QA-1; never production). Each case applies the
# files it stacks on first (PR #680, #684, #686 and the earlier follow ups), on production's version of
# zella_erase_customer and on main's pending #215, #223 and both. The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
# changed function exactly (definition, owner, grants). race.sh copies a table in a second session during the
# erasure, finishes one during it, and copies a table of a new export copying a table after the erasure began. The
# rollback refuses while an export an erasure marked is still being made (ROLLBACK_BLOCKED). "with #283 first": #283's
# file (a verbatim copy, as_283.sql), then this file: zella_export_rows b70d20cf, restored to #283's c35c7bc3. Run-unique database and template names, claimed for
# the whole run; only what the run made is dropped, by its OID.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_erase_ex_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_erase_ex_tpl_$$_$RANDOM}
# Test database names claimed for the whole run: tests/lib/name_claim.sh (#740, on main; this suite's inline copy is
# gone). The isolation check first; a name another run holds is refused; only what this run made is dropped, by its OID.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_erase_customer_export_copies.sql"
RB="$REPO/sql/rollback/zella_erase_customer_export_copies_rollback.sql"
FLOW="$REPO/tests/erase_customer_export_copies/flow.sql"
EVERYTHING="$REPO/tests/erase_customer_everything/flow.sql"
STACK="sql/zella_erase_customer_qualification.sql sql/zella_erase_customer_lost_reason.sql sql/zella_erase_customer_everything.sql sql/zella_erase_customer_call_metadata.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
# every stacked file, stopping at the first that fails: a loop's status is only its last command's, so a failed earlier
# file would go unnoticed (CodeAnt nitpick on #692, run.sh:71)
stack() { local f; for f in $STACK; do q -f "$REPO/$f" > /dev/null || { echo "stacked file $f failed" >&2; return 1; }; done; }
snapshot() { q -c "select pg_get_functiondef(p.oid), p.proowner, p.proacl from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records', 'zella_export_finish', 'zella_export_rows', 'zella_export_files') order by p.proname" \
  || zclaim_fail "the functions' fingerprint could not be read"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_erase_customer', 'zella_erase_customer_records')" \
  || zclaim_fail "the functions' md5s could not be read"; }

# label | files of main's pending versions | md5 of zella_erase_customer and zella_erase_customer_records after this file
# | zella_export_rows before and after this file (production's, or #283's when #283 goes first: as_283.sql is a verbatim
# copy of #283's sql/zella_export_no_model.sql)
cases=(
  "production||4897a9642fe7f31498602ce9081ae84f a212e45aabb4b3e7b50ed4c1dae9a4f1|4adac74824a52691f0c50d87b4109dbb 2c71d4046478bb08a031a91c4257d9c7"
  "with #215|sql/zella_erase_customer_resolution_note.sql|68d8430c5ae02ca854091747063ee719 a212e45aabb4b3e7b50ed4c1dae9a4f1|4adac74824a52691f0c50d87b4109dbb 2c71d4046478bb08a031a91c4257d9c7"
  "with #223|sql/zella_customer_erasure_hold.sql|7a979a8562de6629cb51330a63f7e58a a212e45aabb4b3e7b50ed4c1dae9a4f1|4adac74824a52691f0c50d87b4109dbb 2c71d4046478bb08a031a91c4257d9c7"
  "with #215 and #223|sql/zella_erase_customer_resolution_note.sql sql/zella_customer_erasure_hold.sql|0bb61f0be7e5e1dd13023d36e9647336 a212e45aabb4b3e7b50ed4c1dae9a4f1|4adac74824a52691f0c50d87b4109dbb 2c71d4046478bb08a031a91c4257d9c7"
  "with #283 first|tests/erase_customer_export_copies/as_283.sql|4897a9642fe7f31498602ce9081ae84f a212e45aabb4b3e7b50ed4c1dae9a4f1|c35c7bc3e6fccea14805b970a03dd3b1 b70d20cf0b4e69e054c6c666cede5abe"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label pre want rows <<< "$c"; want=$(echo $want); read -r rows_before rows_after <<< "$rows"
  zclaim_build > /dev/null || { bad "$label: build"; continue; }
  for f in $pre $STACK; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
  before=$(snapshot)
  out=$(q -f "$FLOW" 2>&1)
  [[ $? -ne 0 && "$out" == *'TEST_FAIL'* ]] && ok "$label: without the file the flow fails" || bad "$label: flow before the file: $out"
  q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "$label: applies, and again" || bad "$label: apply"
  [ "$(md5s)" = "$want" ] && ok "$label: new versions $want" || bad "$label: md5 $(md5s)"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_export_finish(uuid,uuid,boolean,text,text)'::regprocedure))")" = 77cae5be7336f6b4593b6e57b8c73be3 ] \
    && ok "$label: zella_export_finish reports the stored status (77cae5be)" || bad "$label: finish md5"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$rows_after" ] \
    && ok "$label: zella_export_rows takes the business's export copy lock before a copy ($rows_after)" || bad "$label: rows md5"
  out=$(q -f "$FLOW" 2>&1) && ok "$label: ready exports holding the customer end, exports being made finish and are ended instead of ready, audited; older exports and other businesses untouched; staff refused" || bad "$label: flow: $out"
  out=$(q -f "$EVERYTHING" 2>&1) && ok "$label: #686's erasure flow still passes" || bad "$label: #686 flow: $out"
  q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && ok "$label: rolls back, and again" || bad "$label: rollback"
  [ "$(snapshot)" = "$before" ] && ok "$label: rollback restores definitions, owner and grants exactly" || bad "$label: rollback drift"
  [ "$(q -c "select (to_regprocedure('public.zella_export_erasure_end()') is null and not exists (select 1 from pg_trigger where tgname = 'zella_export_erasure_end'))::text")" = true ] \
    && ok "$label: rollback drops the trigger zella_export_erasure_end and its function" || bad "$label: trigger left after rollback"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_export_finish(uuid,uuid,boolean,text,text)'::regprocedure))")" = 323275293be575c3c43bb3a0982eff14 ] \
    && ok "$label: rollback restores production's zella_export_finish" || bad "$label: finish rollback"
  [ "$(q -c "select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure))")" = "$rows_before" ] \
    && ok "$label: rollback restores the zella_export_rows it found ($rows_before)" || bad "$label: rows rollback"
  q -f "$MIG" > /dev/null && [ "$(md5s)" = "$want" ] && ok "$label: applies again after the rollback" || bad "$label: reapply"
done

# a table copied by the worker while the erasure runs never keeps the old data (race.sh)
zclaim_build > /dev/null && stack && q -f "$MIG" > /dev/null || bad "build for the race"
out=$(bash "$REPO/tests/erase_customer_export_copies/race.sh" "$DB" 2>&1); [ "$out" = RACE_OK ] && ok "an export copying or finishing during the erasure goes on and is ended, never ready (the jobs are locked first)" || bad "race: $out"

# an export made after the erasure, or approved before it with nothing copied yet, never lists the erased customer's
# removed record files while their objects wait for the clean up (CodeAnt Majors on #692): files.sql
zclaim_build > /dev/null && stack && q -f "$MIG" > /dev/null || bad "build for the files check"
out=$(q -f "$REPO/tests/erase_customer_export_copies/files.sql" 2>&1) && ok "an export never lists the erased customer's removed record files; the business's other files stay listed" || bad "files: $(grep -m1 -o 'TEST_FAIL.*' <<< "$out" | cut -c1-200)"
# an erasure that runs while the rollback is under way never leaves a marked export with no trigger to end it
# (CodeAnt Major on #692): the rollback takes the customers lock an erasure takes first (rollback_race.sh)
zclaim_build > /dev/null && stack && q -f "$MIG" > /dev/null || bad "build for the rollback race"
out=$(bash "$REPO/tests/erase_customer_export_copies/rollback_race.sh" "$DB" "$RB" 2>&1); [[ "$out" == RACE_OK* ]] \
  && ok "an erasure during the rollback waits for it and runs the restored erasure, or the rollback waits for the erasure: never a marked export with no trigger ($out)" || bad "rollback race: $out"
# an export the erasure marked while it was being made: the rollback refuses while it is still being made (its trigger
# is what ends it when it finishes), nothing changes; once it has finished (ended by the trigger) the rollback runs
# (probe A of the tenant review, as a test)
zclaim_build > /dev/null && stack && q -f "$MIG" > /dev/null || bad "build for the pending export"
j=$(q <<'SQL'
create temp table pe (j uuid, t text) on commit preserve rows;
do $$
declare o uuid := gen_random_uuid(); biz uuid; t uuid; j uuid;
begin
  insert into auth.users (id, email, email_confirmed_at) values (o, 'ex-pend-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Pending export', id, true from public.industries limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone, created_at) values (biz, 'PENDSECRET', '+15555550186', now() - interval '1 day') returning id into t;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
    values (o, 'Test export', biz, 'Pending export', 'running', 1, gen_random_uuid(), now(), now(), '{"done": ["customers"]}') returning id into j;
  insert into public.business_export_tables (job_id, table_name, row_count) values (j, 'customers', 1);
  insert into public.business_export_rows (job_id, table_name, k, r) select j, 'customers', c.id::text, to_jsonb(c) from public.customers c where c.id = t;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, t);
  insert into pe values (j, null);
end $$;
select j from pe;
SQL
)
before=$(snapshot); out=$(q -f "$RB" 2>&1)
[[ "$out" == *"ROLLBACK_BLOCKED: 1 export(s) an erasure marked are still being made"* && "$(snapshot)" == "$before" \
   && "$(q -c "select count(*) from pg_trigger where tgname = 'zella_export_erasure_end'")" = 1 ]] \
  && ok "an export an erasure marked is still being made: the rollback refuses (ROLLBACK_BLOCKED), nothing changes" || bad "rollback with a pending export: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out")"
fin=$(q -c "select public.zella_export_finish('$j', (select claim_token from public.business_export_jobs where id = '$j'), true, '$j/manifest.json', null)")
st=$(q -c "select status from public.business_export_jobs where id = '$j'")
out=$(q -f "$RB" 2>&1) && [ "$st" = expired ] && ok "once it has finished (ended by the trigger: $fin, stored $st), the rollback runs" || bad "rollback after the export finished: $st $(grep -m1 ERROR <<< "$out")"

# guards: without the files it stacks on, on an unknown version and outside read committed, nothing changes
zclaim_build > /dev/null || bad "build for the order check"
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* && "$(snapshot)" == "$before" ]] && ok "refused on production's version without the files it stacks on (VERSION_MISMATCH), nothing changes" || bad "order guard: $out"
# the unknown version is of the guarded function, zella_erase_customer_records, on top of the files it stacks on, so
# the refusal is the version check's, not the missing prerequisite's (CodeAnt nitpick, PR #692)
for f in $STACK; do q -f "$REPO/$f" > /dev/null || bad "guard setup $f"; done
q -c "do \$d\$ begin execute regexp_replace(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure), 'begin', 'begin perform 1;'); end \$d\$" > /dev/null
before=$(snapshot)
out=$(q -f "$MIG" 2>&1); [[ "$out" == *"zella_erase_customer_records(uuid,uuid) is not a version this file was written for"* && "$(snapshot)" == "$before" ]] \
  && ok "an unknown version of zella_erase_customer_records is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
out=$(q -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* && "$(snapshot)" == "$before" ]] && ok "the rollback refuses an unknown version (ROLLBACK_DRIFT), nothing changes" || bad "rollback guard: $out"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
echo "erase_customer_export_copies: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
