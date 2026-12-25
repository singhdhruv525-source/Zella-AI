#!/usr/bin/env bash
# Zella Voice: zella_erase_customer_export_copies on the isolated build of production's schema (QA-1; never production). Each case applies the
# file it stacks on first (follow up 1). The flow (flow.sql) fails before this file (QA-3) and
# passes after it; #686's flow (tests/erase_customer_everything/flow.sql) still passes. The rollback restores every
# changed function exactly (definition, owner, grants). race.sh copies a table in a second session during the
# erasure, finishes one during it, and copies a table of a new export copying a table after the erasure began. The
# rollback refuses while an export an erasure marked is still being made, and while any stored record-files object has no
# ready record file, one case per state (ROLLBACK_BLOCKED). Run-unique database and template names, claimed for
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
# production already has #680, #684, #686, #215, #223 and #283 (sql/MANIFEST), so only follow up 1 is applied first (23 Dec 2026)
STACK="sql/zella_erase_customer_call_metadata.sql"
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

# label | the applied file whose state just before it is built (empty: production now) | md5 of zella_erase_customer and
# zella_erase_customer_records after this file | zella_export_rows before and after this file
# (production has sql/zella_quarantined_events.sql and sql/zella_export_list.sql since 23 Dec 2026, so it is one case)
# The two earlier states: zella_erase_customer before #728 (sql/zella_merge_keeps_opt_out.sql; a278daab), and production
# before #255 (sql/zella_staff_own_work.sql), which came before #728, so it has a278daab too. Until 25 Dec 2026 they
# were made by running those files' rollbacks on production now; the files applied on 25 Dec 2026 replaced
# zella_merge_customers and zella_complete_task, which those rollbacks check, so both refuse now (ROLLBACK_DRIFT).
# Each case is built as production just before the file instead (tests/lib/build_live.sh --until).
cases=(
  "production||e41f3d8ba1385e7e376ba2392f088f36 f5575f4fa9f8b20cbc0442d0d0318687|6f9bd54e71466fb35f0187bbaa44f068 312e5f24eccdeed2ddf58b03dfff7133"
  "before #728|zella_merge_keeps_opt_out|a278daabcdd89449c3eacaff4f68accf f5575f4fa9f8b20cbc0442d0d0318687|6f9bd54e71466fb35f0187bbaa44f068 312e5f24eccdeed2ddf58b03dfff7133"
  "before zella_staff_own_work|zella_staff_own_work|a278daabcdd89449c3eacaff4f68accf f5575f4fa9f8b20cbc0442d0d0318687|6f9bd54e71466fb35f0187bbaa44f068 312e5f24eccdeed2ddf58b03dfff7133"
)
for c in "${cases[@]}"; do
  IFS='|' read -r label state want rows <<< "$c"; want=$(echo $want); read -r rows_before rows_after <<< "$rows"
  zclaim_build ${state:+--until "$state"} > /dev/null || { bad "$label: build"; continue; }
  for f in $STACK; do q -f "$REPO/$f" > /dev/null || bad "$label: setup $f"; done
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
# removed record files while their objects wait for the clean up (CodeAnt Majors on #692), nor a record file the
# content check refused or has not passed yet (only ready files, review of 25 Dec 2026): files.sql
zclaim_build > /dev/null && stack && q -f "$MIG" > /dev/null || bad "build for the files check"
out=$(q -f "$REPO/tests/erase_customer_export_copies/files.sql" 2>&1) && ok "an export never lists the erased customer's removed record files, nor a file the content check refused or has not passed yet; the business's other files stay listed" || bad "files: $(grep -m1 -o 'TEST_FAIL.*' <<< "$out" | cut -c1-200)"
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
  insert into public.businesses (name, industry_id, is_active) select 'Pending export', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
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

# the rollback puts production's file list back, which offers every stored object of a business, where this file's
# offers a record file only while its row is ready. So it refuses, and changes nothing, while any object stored in the
# record-files bucket has no ready row (the whole difference between the two lists; audit of 25 Dec 2026, first found as
# the CodeAnt Security nitpick on #692): the count is in the message, with what a person must do first, since nothing
# deletes those objects by itself (the record-files clean-up has no schedule in production). It runs once they are
# deleted from storage. A ready file never stops it, nor a removed one whose object is already gone
zclaim_build > /dev/null && stack && q -f "$MIG" > /dev/null || bad "build for the waiting files"
read -r erased refused <<< "$(q <<'SQL'
create temp table wf (erased text, refused text) on commit preserve rows;
do $$
declare o uuid := gen_random_uuid(); biz uuid; t uuid; k uuid; r1 uuid; r2 uuid;
begin
  insert into auth.users (id, email, email_confirmed_at) values (o, 'ex-wait-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Waiting files', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active');
  insert into public.crm_record_types (business_id, key, singular, plural, statuses) values (biz, 'vehicle', 'Vehicle', 'Vehicles', '["open", "closed"]'::jsonb);
  insert into public.customers (business_id, first_name, created_at) values (biz, 'WAITSECRET', now() - interval '1 day') returning id into t;
  insert into public.customers (business_id, first_name, created_at) values (biz, 'WAITKEPT', now() - interval '1 day') returning id into k;
  insert into public.crm_records (business_id, customer_id, type_key, title, status, data, unique_key) values (biz, t, 'vehicle', 'Erased car', 'open', '{}'::jsonb, 'wait692-a') returning id into r1;
  insert into public.crm_records (business_id, customer_id, type_key, title, status, data, unique_key) values (biz, k, 'vehicle', 'Kept car', 'open', '{}'::jsonb, 'wait692-b') returning id into r2;
  insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, status)
    values (biz, r1, biz || '/' || r1 || '/erased.jpg', 'erased.jpg', 'image/jpeg', 100, 'photo', 'ready'),
           (biz, r2, biz || '/' || r2 || '/kept.jpg', 'kept.jpg', 'image/jpeg', 100, 'photo', 'ready'),
           (biz, r2, biz || '/' || r2 || '/refused.jpg', 'refused.jpg', 'image/jpeg', 100, 'photo', 'rejected'),
           -- removed long ago, its object already deleted by the clean up: nothing is stored, so nothing to wait for
           (biz, r2, biz || '/' || r2 || '/gone.jpg', 'gone.jpg', 'image/jpeg', 100, 'photo', 'removed');
  insert into storage.objects (bucket_id, name) values ('record-files', biz || '/' || r1 || '/erased.jpg'), ('record-files', biz || '/' || r2 || '/kept.jpg'),
    ('record-files', biz || '/' || r2 || '/refused.jpg');
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, t);
  if (select status from public.crm_record_files where record_id = r1) <> 'removed' then raise exception 'TEST_FAIL: the erasure did not remove the file'; end if;
  insert into wf values (biz || '/' || r1 || '/erased.jpg', biz || '/' || r2 || '/refused.jpg');
end $$;
select erased || ' ' || refused from wf;
SQL
)"
files_md5() { q -c "select md5(pg_get_functiondef('public.zella_export_files(uuid,uuid)'::regprocedure))"; }
cleaned() { q -c "delete from storage.objects where bucket_id = 'record-files' and name = '$1'" -c "select public.zella_record_files_purged(array['$1'])" > /dev/null; }   # what the clean up does for one file
before=$(snapshot); out=$(q -f "$RB" 2>&1)
[[ "$out" == *"ROLLBACK_BLOCKED: 2 stored object(s) in the record-files bucket have no ready record file"* && "$(snapshot)" == "$before" \
   && "$(q -c "select count(*) from pg_trigger where tgname = 'zella_export_erasure_end'")" = 1 ]] \
  && ok "an erased customer's removed file and a refused file are still stored: the rollback refuses (ROLLBACK_BLOCKED, naming the count), nothing changes" || bad "rollback with waiting files: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out") files $(files_md5)"
# what the refusal tells the person to do: delete the objects from storage (the clean-up by hand, and a manual delete where
# the row has purged_at set), then run it again; never that a clean-up will do it by itself
[[ "$out" == *"delete them from storage first"* && "$out" == *"record-files clean-up by hand"* && "$out" == *"purged_at"* && "$out" == *"then run this file again"* \
   && "$out" != *"et the clean"* ]] \
  && ok "the refusal says what to do first: delete the objects from storage (the clean-up by hand; a manual delete where purged_at is set), then run it again" || bad "the refusal's words: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out" | cut -c1-400)"
cleaned "$erased"; out=$(q -f "$RB" 2>&1)
[[ "$out" == *"ROLLBACK_BLOCKED: 1 stored object(s) in the record-files bucket have no ready record file"* && "$(snapshot)" == "$before" ]] \
  && ok "one of them cleaned up, the other still stored: the rollback still refuses, nothing changes" || bad "rollback with one waiting file: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out") files $(files_md5)"
cleaned "$refused"; out=$(q -f "$RB" 2>&1) && [ "$(files_md5)" = 580156e5758c1d2fbbcae6e8387969c0 ] \
  && [ "$(q -c "select count(*) from pg_trigger where tgname = 'zella_export_erasure_end'")" = 0 ] \
  && ok "once they are deleted from storage the rollback runs (a ready file and a removed one with nothing stored never stop it), and again" || bad "rollback after the clean up: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out")"
q -f "$RB" > /dev/null 2>&1 || bad "second rollback after the clean up"

# one case per state an object can be in without a ready row, each on its own copy with a ready file beside it: every
# one blocks the rollback (count 1, nothing changed), and with only ready files stored it runs. "purged" is a row the
# clean-up recorded as purged (purged_at set) whose object is still stored: the clean-up never lists it again, so only
# a manual delete removes it
for state in checking pending purged rejected removed "no row"; do
  zclaim_build > /dev/null && stack && q -f "$MIG" > /dev/null || { bad "build for a stored object in state: $state"; continue; }
  obj=$(q -v state="$state" <<'SQL'
create temp table ws (obj text) on commit preserve rows;
select set_config('zt.state', :'state', false);
do $$
declare o uuid := gen_random_uuid(); biz uuid; k uuid; r uuid; st text := current_setting('zt.state'); p text;
begin
  insert into auth.users (id, email, email_confirmed_at) values (o, 'ex-state-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Stored states', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active');
  insert into public.crm_record_types (business_id, key, singular, plural, statuses) values (biz, 'vehicle', 'Vehicle', 'Vehicles', '["open", "closed"]'::jsonb);
  insert into public.customers (business_id, first_name, created_at) values (biz, 'STATEKEPT', now() - interval '1 day') returning id into k;
  insert into public.crm_records (business_id, customer_id, type_key, title, status, data, unique_key) values (biz, k, 'vehicle', 'Kept car', 'open', '{}'::jsonb, 'state692') returning id into r;
  p := biz || '/' || r || '/subject.jpg';
  insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, status)
    values (biz, r, biz || '/' || r || '/kept.jpg', 'kept.jpg', 'image/jpeg', 100, 'photo', 'ready');
  if st <> 'no row' then
    insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, status, removed_at, purged_at)
      values (biz, r, p, 'subject.jpg', 'image/jpeg', 100, 'photo', case st when 'purged' then 'removed' else st end,
              case when st in ('purged', 'removed') then now() end, case when st = 'purged' then now() end);
  end if;
  insert into storage.objects (bucket_id, name) values ('record-files', biz || '/' || r || '/kept.jpg'), ('record-files', p);
  insert into ws values (p);
end $$;
select obj from ws;
SQL
  ); obj=$(tail -1 <<< "$obj")
  before=$(snapshot); out=$(q -f "$RB" 2>&1)
  [[ -n "$obj" && "$out" == *"ROLLBACK_BLOCKED: 1 "* && "$(snapshot)" == "$before" && "$(files_md5)" = 7886e2781b73f77b0f1e7472d9093730 \
     && "$(q -c "select count(*) from pg_trigger where tgname = 'zella_export_erasure_end'")" = 1 ]] \
    && ok "a stored object whose record file is $state: the rollback refuses (ROLLBACK_BLOCKED, 1), nothing changes" \
    || bad "rollback with a stored object in state $state: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out" | cut -c1-200) files $(files_md5)"
  q -c "delete from storage.objects where bucket_id = 'record-files' and name = '$obj'" > /dev/null
  out=$(q -f "$RB" 2>&1) && [ "$(files_md5)" = 580156e5758c1d2fbbcae6e8387969c0 ] \
    && ok "$state: once that object is deleted and only ready files are stored, the rollback runs" || bad "rollback after deleting the $state object: $(grep -m1 -E 'ERROR|ROLLBACK' <<< "$out" | cut -c1-200)"
done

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
