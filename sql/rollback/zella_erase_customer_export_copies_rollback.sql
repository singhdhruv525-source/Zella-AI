-- Zella Voice: undoes sql/zella_erase_customer_export_copies.sql exactly: zella_erase_customer_records goes back to
-- follow up 1's version, with its owner and grants, and the trigger zella_export_erasure_end and its function are
-- dropped, zella_export_finish goes back to production's version, and zella_export_rows to the version the file
-- found (production's, or #283's). No row changes (exports already ended stay ended). Refuses (ROLLBACK_DRIFT) if it changed since; safe to
-- run twice. Run it before sql/rollback/zella_erase_customer_call_metadata_rollback.sql, and before #283's rollback
-- (sql/rollback/zella_export_no_model_rollback.sql) when #283 went first, with the owner's approval.
-- REFUSED WHILE AN EXPORT AN ERASURE MARKED IS STILL BEING MADE (ROLLBACK_BLOCKED, naming the count; nothing changes;
-- found by review): an export being made when a customer was erased is marked (audit export.erasure_pending) and only
-- this file's trigger, zella_export_erasure_end, ends it when it finishes. Dropping the trigger would let it finish
-- 'ready' for 7 days, still holding the customer as they were before the erasure. Wait for those exports to finish (the
-- trigger ends them) and run it again.
-- REFUSED WHILE A STORED OBJECT IN THE RECORD-FILES BUCKET HAS NO READY RECORD FILE (ROLLBACK_BLOCKED, naming the count;
-- nothing changes; CodeAnt Security nitpick on #692, made complete by the audit of 25 Dec 2026): production's
-- zella_export_files, which this file puts back, lists every stored object of a business; this file's lists a record
-- file only while its row is ready. The difference is every object in the bucket with no ready row: one whose row is
-- removed (an erased customer's), rejected (refused by the content check), pending or checking (not checked yet), or
-- that has no row at all. Each would be offered to an export again, so the rollback refuses while one is stored.
-- NOTHING DELETES THEM BY ITSELF: the record-files clean-up (the "cleanup" action of the record-files function, which
-- calls zella_record_file_cleanup) has no schedule in production. Before the rollback, a person deletes those objects
-- from storage: run the record-files clean-up by hand (it deletes removed and refused files, and, once a day old,
-- uploads nobody finished and objects with no row), and delete by hand any object the clean-up never lists: one whose
-- row has purged_at set but whose object is still stored. An upload under way (pending or checking, less than a day
-- old) becomes ready or refused when its check ends. Then run this file again. To see them:
--   select o.name from storage.objects o where o.bucket_id = 'record-files'
--    and not exists (select 1 from public.crm_record_files f where f.path = o.name and f.status = 'ready');
-- What is removed after the rollback is listed until it is deleted from storage, as in production: that is what
-- rolling this file back means.
-- The customers table, then the jobs table are locked in exclusive mode first
-- (an erasure under way finishes first, one that starts later runs the restored erasure; CodeAnt on #692), for the short transaction
-- (plain reads go on; every lock waits at most 2 seconds, AI-12): an erasure locks the business's live exports before it
-- marks one, so one under way finishes first and its mark is counted, and one that starts later waits for the rollback.
-- Rules: DB-4, NN-10, AI-12, D-139.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
-- customers first (CodeAnt Major on #692): zella_erase_customer locks the customer's row (FOR UPDATE, a ROW SHARE lock
-- on customers) before it calls zella_erase_customer_records, and EXCLUSIVE conflicts with it. So an erasure already
-- under way finishes first (its mark is then counted below), and one that starts later waits here and then calls the
-- function as this rollback put it back. Without this, an erasure could wait on the jobs lock inside this file's body,
-- go on once the rollback committed, and mark an export that no trigger would end. Reads go on; writes to customers
-- wait for this short transaction (the lock itself waits at most 2 seconds, AI-12). Same order as the erasure:
-- customers, then the export jobs.
lock table public.customers in exclusive mode;
lock table public.business_export_jobs in exclusive mode;
do $$
declare n bigint;
begin
  select count(*) into n from public.business_export_jobs j
   where j.status in ('approved', 'running')
     and exists (select 1 from public.audit_logs a where a.action = 'export.erasure_pending' and a.entity_type = 'business_export'
                  and a.entity_id = j.id);
  if n > 0 then
    raise exception 'ROLLBACK_BLOCKED: % export(s) an erasure marked are still being made; this file''s trigger ends them when they finish (D-139), so it is not rolled back now: let them finish, then run it again', n;
  end if;
  -- the file list (CodeAnt Security nitpick on #692; one complete condition since the audit of 25 Dec 2026): this file
  -- puts production's zella_export_files back, which lists every stored object of a business, where this file's lists
  -- a record file only while its row is ready. So not while any object in the record-files bucket has no ready row
  -- (removed, refused, not checked yet, purged on paper but still stored, or no row at all): that is exactly what the
  -- restored list would offer and this file's does not, also to an export being made now that no erasure marked. The
  -- stored object is what counts, matched to its row by path as zella_export_files does. Only while zella_export_files
  -- is still this file's version: a second run has nothing to put back
  if to_regprocedure('public.zella_export_files(uuid,uuid)') is not null
     and md5(pg_get_functiondef('public.zella_export_files(uuid,uuid)'::regprocedure)) = '7886e2781b73f77b0f1e7472d9093730' then
    select count(*) into n from storage.objects o
     where o.bucket_id = 'record-files'
       and not exists (select 1 from public.crm_record_files f where f.path = o.name and f.status = 'ready');
    if n > 0 then
      raise exception 'ROLLBACK_BLOCKED: % stored object(s) in the record-files bucket have no ready record file (removed, refused, not checked yet, or with no row); the export file list this file puts back would offer them to an export again, so it is not rolled back now. Nothing deletes them by itself: delete them from storage first, by running the record-files clean-up by hand, and by a manual delete for any object whose row has purged_at set but which is still stored (the clean-up never deletes those), then run this file again', n;
    end if;
  end if;
end $$;

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', '3b7350fa6dfc29742a76b5de62c8a3f1') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', '3b7350fa6dfc29742a76b5de62c8a3f1')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', '3b7350fa6dfc29742a76b5de62c8a3f1') ? v then
    if (length(d) - length(replace(d, $o$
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
$function$$o$, ''))) / length($o$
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
$function$$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$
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
$function$$o$, $n$
end
$function$$n$);
    if md5(d) <> jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', '3b7350fa6dfc29742a76b5de62c8a3f1') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', '3b7350fa6dfc29742a76b5de62c8a3f1') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;

-- zella_export_finish back to production's version
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_finish(uuid,uuid,boolean,text,text)');
  old_text constant text := $o$   where id = j.id
   returning status into v_status;   -- the stored status: an export an erasure ended is 'expired' (zella_export_erasure_end)
  if v_status in ('ready', 'failed', 'expired') then$o$;
  new_text constant text := $n$   where id = j.id;
  if v_status in ('ready', 'failed') then$n$;
  known constant jsonb := jsonb_build_object('77cae5be7336f6b4593b6e57b8c73be3', '323275293be575c3c43bb3a0982eff14');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_export_finish is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already restored
  if not known ? v then raise exception 'ROLLBACK_DRIFT: unexpected public.zella_export_finish definition'; end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_export_finish definition'; end if;
  execute d;
end $zdo$;

-- zella_export_rows back to the version this file found (production's, or #283's)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_rows(uuid,uuid,text,text,integer)');
  old_text constant text := $o$  if not exists (select 1 from business_export_tables where job_id = j.id and table_name = p_table) then
    -- the business's export copy lock, shared (D-139 follow up 2, PRV-5): a customer erasure of this business takes it
    -- exclusively, so this copy waits for an erasure in progress and copies what it left, and an erasure waits for
    -- this copy and then marks the export, which ends when it finishes (zella_export_erasure_end)
    perform pg_advisory_xact_lock_shared(hashtextextended('zella_export_copy:' || j.business_id::text, 0));
$o$;
  new_text constant text := $n$  if not exists (select 1 from business_export_tables where job_id = j.id and table_name = p_table) then
$n$;
  known constant jsonb := jsonb_build_object('2c71d4046478bb08a031a91c4257d9c7', '4adac74824a52691f0c50d87b4109dbb', 'b70d20cf0b4e69e054c6c666cede5abe', 'c35c7bc3e6fccea14805b970a03dd3b1', '312e5f24eccdeed2ddf58b03dfff7133', '6f9bd54e71466fb35f0187bbaa44f068');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_export_rows is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already restored
  if not known ? v then raise exception 'ROLLBACK_DRIFT: unexpected public.zella_export_rows definition'; end if;
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'ROLLBACK_DRIFT: the export copy lock in zella_export_rows was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_export_rows definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: the stored zella_export_rows differs after the restore'; end if;
end $zdo$;

-- the trigger that ends an export finishing after an erasure, and its function (absent or this file's version)
do $zdo$ begin
  if to_regprocedure('public.zella_export_erasure_end()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_export_erasure_end()'))) <> 'd2cd6678175e81c9123c373d541ac1ed' then
    raise exception 'ROLLBACK_DRIFT: public.zella_export_erasure_end() changed';
  end if;
end $zdo$;
set local client_min_messages = warning;
drop trigger if exists zella_export_erasure_end on public.business_export_jobs;
drop function if exists public.zella_export_erasure_end();
-- zella_export_files back to production's version exactly (580156e5758c1d2fbbcae6e8387969c0), from this file's
do $zdo$
declare v text;
begin
  if to_regprocedure('public.zella_export_files(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_export_files is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_export_files(uuid,uuid)'::regprocedure));
  if v = '580156e5758c1d2fbbcae6e8387969c0' then return; end if;   -- already done
  if v <> '7886e2781b73f77b0f1e7472d9093730' then raise exception 'ROLLBACK_DRIFT: public.zella_export_files changed since (%)', v; end if;
  execute $fn$
CREATE OR REPLACE FUNCTION public.zella_export_files(p_id uuid, p_token uuid)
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
                     from storage.objects o where o.bucket_id in ('business-documents', 'record-files') and o.name like j.business_id::text || '/%'), '[]'::jsonb);
end
$function$
$fn$;
  if md5(pg_get_functiondef('public.zella_export_files(uuid,uuid)'::regprocedure)) <> '580156e5758c1d2fbbcae6e8387969c0' then
    raise exception 'ROLLBACK_DRIFT: the restored zella_export_files is not production''s version';
  end if;
end $zdo$;

commit;
