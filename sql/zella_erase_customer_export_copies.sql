-- Zella Voice: erasing a customer also reaches the copies of them in business exports (owner decision D-139, follow
-- up 2; PRV-5). Stacked on sql/zella_erase_customer_call_metadata.sql (D-139 follow up 1).
--
-- PURPOSE: a whole business export (sql/zella_business_export.sql) copies every table into business_export_rows while it
-- is made, and writes files into the private business-exports bucket, kept for 7 days. An erased customer stayed
-- in both.
-- WHAT (zella_erase_customer_records only, for exports of the erasing business that can hold the customer, that is made
-- after the customer existed):
--   1. A ready export ends now: status expired, expires_at now, so no new download link is issued and it leaves the
--      admin page (which offers a new export). The link emailed to the owner
--      (#269) is checked on our server at each use, so it stops at once too (D-368). A storage address signed before can't
--      be ended: one the owner's page handed out lasts 5 minutes; the old admin download's (removed by #258) lasts until
--      sql/zella_export_file_purge.sql (PR #700, behind export_file_purge_live, off) has deleted the files or it expires. Audited as export.ended_for_erasure.
--   2. An export being made (approved or running with copies taken) is left to finish (owner decision D-230, 6 Dec
--      2026: the task already under way goes first; the erasure never stops or restarts it). It is marked (audit export.erasure_pending),
--      and the new trigger zella_export_erasure_end (before update of status on business_export_jobs) ends it the moment
--      it finishes, instead of making it ready: status expired, expires_at now, audited export.ended_for_erasure. So it
--      is never emailed, opened or downloaded, and sql/zella_export_file_purge.sql (PR #700) deletes its files.
--   3. The business's live exports are locked first (FOR UPDATE): a finish in progress (zella_export_finish locks its
--      job) commits before the reads above, so a just-finished export is ended in 1; a later finish waits for the
--      erasure and then sees the mark; a table copy in progress commits first, so its job is marked (found by review).
--   3b. An export made after that scan, even while the erasure runs, is not locked by it (found by review): the
--      erasure first takes the business's export copy lock exclusively, and zella_export_rows takes it shared before it
--      copies a table, so such a copy waits for the erasure and copies the customer already erased, and a copy in
--      progress commits before the erasure marks its export.
--   1b. A ready export whose 7 days ran out but which zella_export_claim hasn't marked expired yet is ended and audited
--      too (found by review): its files are still stored, and the purge finds it by its status.
--   4. zella_export_finish returns and audits the status actually stored (found by review): 'expired' for an export
--      the trigger ended, never 'ready'; the business-export worker reports that as ended by an erasure.
--   The audit records hold no personal data.
--   Not done here: deleting the files stored in the business-exports bucket; sql/zella_export_file_purge.sql (PR #700)
--   deletes the files of every ended export once its switch is on.
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 1's version 3b7350fa6dfc29742a76b5de62c8a3f1
-- (-> f5575f4fa9f8b20cbc0442d0d0318687) or this file's, and zella_export_erasure_end absent or this file's
-- (d2cd6678175e81c9123c373d541ac1ed), and zella_export_finish production's (323275293be575c3c43bb3a0982eff14 ->
-- 77cae5be7336f6b4593b6e57b8c73be3) or this file's, and zella_export_rows production's (4adac74824a52691f0c50d87b4109dbb
-- -> 2c71d4046478bb08a031a91c4257d9c7) or #283's (sql/zella_export_no_model.sql, c35c7bc3e6fccea14805b970a03dd3b1 ->
-- b70d20cf0b4e69e054c6c666cede5abe; production's now) or sql/zella_export_list.sql's (D-185, F-18, applied 23 Dec 2026,
-- 6f9bd54e71466fb35f0187bbaa44f068 -> 312e5f24eccdeed2ddf58b03dfff7133) or this file's. sql/zella_export_list.sql accepts only
-- production's, so it goes BEFORE this one; otherwise VERSION_MISMATCH and nothing changes.
-- ORDER: right after sql/zella_erase_customer_call_metadata.sql. Runs at read committed only, after the schema change
-- lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged.
-- TESTS: tests/erase_customer_export_copies/run.sh (isolated local test database only).
-- zella_export_files (production's 580156e5 -> 7886e278, or this file's): a record file is listed only while its row is
-- ready (it passed its content check). One whose row is removed (an erased customer's, waiting for
-- zella_record_file_cleanup), rejected (refused by the check, waiting for the same clean up), pending or checking (not
-- checked yet) or missing (fail closed) is never listed, so an export with nothing copied at the erasure, which is not
-- marked, never offers it (CodeAnt Majors on #692; review of 25 Dec 2026); the rollback puts production's version back exactly.
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_export_copies_rollback.sql restores the function exactly and
-- drops the trigger and its function, and restores production's zella_export_finish; run it before follow up 1's rollback. Exports ended in between stay ended.
-- It refuses (ROLLBACK_BLOCKED, nothing changed) while an export an erasure marked is still being made, and while any object
-- stored in the record-files bucket has no ready record file (removed, refused, not checked yet, or with no row):
-- production's file list would offer it again. Nothing deletes those by itself (the record-files clean-up has no
-- schedule): a person deletes them from storage first, as the rollback's header says. DEPLOY: database only, owner's approval (NN-4).
-- Rules: PRV-5, TEN-1, TEN-7, DB-1 to DB-4, DB-13, QA-3. Owner decisions: D-139, D-230.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';   -- every lock waits at most 2 seconds (AI-12): the trigger below locks business_export_jobs

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('3b7350fa6dfc29742a76b5de62c8a3f1', 'f5575f4fa9f8b20cbc0442d0d0318687') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('3b7350fa6dfc29742a76b5de62c8a3f1', 'f5575f4fa9f8b20cbc0442d0d0318687')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('3b7350fa6dfc29742a76b5de62c8a3f1', 'f5575f4fa9f8b20cbc0442d0d0318687') ? v then
    if (length(d) - length(replace(d, $o$
end
$function$$o$, ''))) / length($o$
end
$function$$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$
end
$function$$o$, $n$
  -- copies in business exports (D-139 follow up 2), for exports that can hold the customer (made after they existed):
  -- a ready export ends now, so no new download link is issued. An export being made is left to finish (owner,
  -- 6 Dec 2026: the task already under way goes first): it is marked (export.erasure_pending), and when it finishes
  -- the trigger zella_export_erasure_end ends it at once instead of making it ready, so nothing holding the erased
  -- customer can be downloaded and the export file purge deletes its files. Audited, without personal data.
  -- The business's live exports are locked first: a finish in progress (zella_export_finish locks its job) commits
  -- before the reads below, and one that comes later waits for this erasure and then sees its mark; a table copy in
  -- progress (a key share lock through business_export_tables' foreign key) commits first, so its job is marked.
  -- The business's export copy lock is taken first, exclusively: a copy (zella_export_rows takes it shared before it
  -- reads a table) of an export made after the scan below, even one made while this erasure runs, waits for this
  -- erasure and copies the customer already erased; a copy in progress commits first and its job is marked below.
  perform pg_advisory_xact_lock(hashtextextended('zella_export_copy:' || p_business_id::text, 0));
  perform 1 from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('ready', 'approved', 'running') for update;
  with ended as (
    -- also one whose 7 days ran out but is still 'ready' (zella_export_claim marks those expired later): its files are
    -- still stored, so it is ended and audited too, and the export file purge finds it
    update public.business_export_jobs j set status = 'expired', expires_at = least(coalesce(j.expires_at, now()), now())
     where j.business_id = p_business_id and j.status = 'ready'
       and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
    returning j.id)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.ended_for_erasure', 'business_export', ended.id, jsonb_build_object('reason', 'customer_erased') from ended;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.erasure_pending', 'business_export', j.id, jsonb_build_object('reason', 'customer_erased')
    from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('approved', 'running')
     and exists (select 1 from public.business_export_tables t where t.job_id = j.id);
end
$function$$n$);
    if md5(d) <> jsonb_build_object('3b7350fa6dfc29742a76b5de62c8a3f1', 'f5575f4fa9f8b20cbc0442d0d0318687') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('3b7350fa6dfc29742a76b5de62c8a3f1', 'f5575f4fa9f8b20cbc0442d0d0318687') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;

-- An export made while a customer was being erased ends as soon as it finishes, instead of becoming ready (owner
-- decision D-230, 6 Dec 2026: the export under way finishes first; PRV-5). Absent or exactly this file's version.
do $zdo$ begin
  if to_regprocedure('public.zella_export_erasure_end()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_export_erasure_end()'))) <> 'd2cd6678175e81c9123c373d541ac1ed' then
    raise exception 'VERSION_MISMATCH: public.zella_export_erasure_end() exists with another definition';
  end if;
end $zdo$;
create or replace function public.zella_export_erasure_end()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if new.status = 'ready' and old.status is distinct from 'ready'
     and exists (select 1 from public.audit_logs a where a.action = 'export.erasure_pending' and a.entity_type = 'business_export'
                   and a.entity_id = new.id and a.business_id = new.business_id) then
    new.status := 'expired';
    new.expires_at := now();
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (new.business_id, 'export.ended_for_erasure', 'business_export', new.id, jsonb_build_object('reason', 'customer_erased', 'when', 'finished'));
  end if;
  return new;
end
$function$;
revoke all on function public.zella_export_erasure_end() from public, anon, authenticated, service_role;
set local client_min_messages = warning;
drop trigger if exists zella_export_erasure_end on public.business_export_jobs;
create trigger zella_export_erasure_end before update of status on public.business_export_jobs
  for each row execute function public.zella_export_erasure_end();

-- zella_export_finish reports the status actually stored (CodeAnt on #692): an export the trigger above ended is
-- 'expired', so the finish returns 'expired' and audits export.expired, never 'ready'; its table copies are dropped
-- as for any finished export. Production's version (sql/zella_business_export.sql) or this file's, else VERSION_MISMATCH.
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_finish(uuid,uuid,boolean,text,text)');
  old_text constant text := $o$   where id = j.id;
  if v_status in ('ready', 'failed') then$o$;
  new_text constant text := $n$   where id = j.id
   returning status into v_status;   -- the stored status: an export an erasure ended is 'expired' (zella_export_erasure_end)
  if v_status in ('ready', 'failed', 'expired') then$n$;
  known constant jsonb := jsonb_build_object('323275293be575c3c43bb3a0982eff14', '77cae5be7336f6b4593b6e57b8c73be3');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_export_finish is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_export_finish is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the finish update was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_export_finish definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored zella_export_finish differs after the change'; end if;
end $zdo$;
-- zella_export_rows takes the business's export copy lock, shared, before it copies a table (CodeAnt on #692): the
-- erasure above takes it exclusively first, so a copy of an export made after the erasure's scan, even one made while
-- the erasure runs, waits for it and copies the customer already erased. Production's version
-- (sql/zella_business_export.sql) or #283's (sql/zella_export_no_model.sql), or this file's; else VERSION_MISMATCH.
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_rows(uuid,uuid,text,text,integer)');
  old_text constant text := $o$  if not exists (select 1 from business_export_tables where job_id = j.id and table_name = p_table) then
$o$;
  new_text constant text := $n$  if not exists (select 1 from business_export_tables where job_id = j.id and table_name = p_table) then
    -- the business's export copy lock, shared (D-139 follow up 2, PRV-5): a customer erasure of this business takes it
    -- exclusively, so this copy waits for an erasure in progress and copies what it left, and an erasure waits for
    -- this copy and then marks the export, which ends when it finishes (zella_export_erasure_end)
    perform pg_advisory_xact_lock_shared(hashtextextended('zella_export_copy:' || j.business_id::text, 0));
$n$;
  known constant jsonb := jsonb_build_object('4adac74824a52691f0c50d87b4109dbb', '2c71d4046478bb08a031a91c4257d9c7', 'c35c7bc3e6fccea14805b970a03dd3b1', 'b70d20cf0b4e69e054c6c666cede5abe', '6f9bd54e71466fb35f0187bbaa44f068', '312e5f24eccdeed2ddf58b03dfff7133');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_export_rows is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_export_rows is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the table copy check in zella_export_rows was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_export_rows definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored zella_export_rows differs after the change'; end if;
end $zdo$;

-- zella_export_files (CodeAnt Majors on #692, 9 Dec 2026): it listed every stored object under the business, so an
-- export made after an erasure, or approved before it with nothing copied yet (such an export is not marked: the rows
-- it copies are the customer already erased, through the copy lock), offered the erased customer's record files while
-- their objects waited for zella_record_file_cleanup. A record file is listed only while its row exists and is ready (fail
-- closed: review of 25 Dec 2026, a file the content check refused, or one not checked yet, was listed too); every other
-- file is, as before. Production's version (580156e5758c1d2fbbcae6e8387969c0) or this file's, otherwise VERSION_MISMATCH.
do $zdo$
declare v text;
begin
  if to_regprocedure('public.zella_export_files(uuid,uuid)') is null or to_regclass('public.crm_record_files') is null then
    raise exception 'VERSION_MISMATCH: public.zella_export_files or crm_record_files is missing';
  end if;
  v := md5(pg_get_functiondef('public.zella_export_files(uuid,uuid)'::regprocedure));
  if v not in ('580156e5758c1d2fbbcae6e8387969c0', '7886e2781b73f77b0f1e7472d9093730') then
    raise exception 'VERSION_MISMATCH: public.zella_export_files is not a version this file was written for (%)', v;
  end if;
end $zdo$;
create or replace function public.zella_export_files(p_id uuid, p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare j business_export_jobs;
begin
  select * into j from business_export_jobs where id = p_id and status = 'running' and claim_token = p_token;
  if j.id is null then raise exception 'NOT_THIS_CLAIM'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('bucket', o.bucket_id, 'path', o.name) order by o.bucket_id, o.name)
                     from storage.objects o where o.bucket_id in ('business-documents', 'record-files') and o.name like j.business_id::text || '/%'
                       -- a record file only while its row exists and is ready (it passed its content check): an erased
                       -- customer's (removed, waiting for zella_record_file_cleanup), one the check refused (rejected,
                       -- waiting for the same clean up), one not checked yet (pending, checking) or one with no row at
                       -- all is never offered (fail closed; CodeAnt and reviewers on #692)
                       and (o.bucket_id <> 'record-files' or exists (select 1 from crm_record_files f where f.path = o.name
                                         and f.status = 'ready'))), '[]'::jsonb);
end
$function$;
do $zdo$ begin
  if md5(pg_get_functiondef('public.zella_export_files(uuid,uuid)'::regprocedure)) <> '7886e2781b73f77b0f1e7472d9093730' then
    raise exception 'VERSION_MISMATCH: the stored zella_export_files differs after the change';
  end if;
end $zdo$;

commit;
