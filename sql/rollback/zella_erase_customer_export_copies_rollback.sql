-- Zella Voice: undoes sql/zella_erase_customer_export_copies.sql exactly: zella_erase_customer_records goes back to
-- follow up 1's version, with its owner and grants, and the trigger zella_export_erasure_end and its function are
-- dropped, and zella_export_finish goes back to production's version. No row changes (exports already ended stay ended). Refuses (ROLLBACK_DRIFT) if it changed since; safe to
-- run twice. Run it before sql/rollback/zella_erase_customer_call_metadata_rollback.sql, with the owner's approval.
-- Rules: DB-4, NN-10.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('a7760aac3aea4a53d3c439c4f43735a0', 'b8afb89752caebe316225e0323343f0d') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('a7760aac3aea4a53d3c439c4f43735a0', 'b8afb89752caebe316225e0323343f0d')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('a7760aac3aea4a53d3c439c4f43735a0', 'b8afb89752caebe316225e0323343f0d') ? v then
    if (length(d) - length(replace(d, $o$
  -- copies in business exports (D-139 follow up 2), for exports that can hold the customer (made after they existed):
  -- a ready export ends now, so no new download link is issued. An export being made is left to finish (owner,
  -- 6 Dec 2026: the task already under way goes first): it is marked (export.erasure_pending), and when it finishes
  -- the trigger zella_export_erasure_end ends it at once instead of making it ready, so nothing holding the erased
  -- customer can be downloaded and the export file purge deletes its files. Audited, without personal data.
  -- The business's live exports are locked first: a finish in progress (zella_export_finish locks its job) commits
  -- before the reads below, and one that comes later waits for this erasure and then sees its mark; a table copy in
  -- progress (a key share lock through business_export_tables' foreign key) commits first, so its job is marked.
  perform 1 from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('ready', 'approved', 'running') for update;
  with ended as (
    update public.business_export_jobs j set status = 'expired', expires_at = now()
     where j.business_id = p_business_id and j.status = 'ready' and (j.expires_at is null or j.expires_at > now())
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
  perform 1 from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('ready', 'approved', 'running') for update;
  with ended as (
    update public.business_export_jobs j set status = 'expired', expires_at = now()
     where j.business_id = p_business_id and j.status = 'ready' and (j.expires_at is null or j.expires_at > now())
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
  perform 1 from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('ready', 'approved', 'running') for update;
  with ended as (
    update public.business_export_jobs j set status = 'expired', expires_at = now()
     where j.business_id = p_business_id and j.status = 'ready' and (j.expires_at is null or j.expires_at > now())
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
    if md5(d) <> jsonb_build_object('a7760aac3aea4a53d3c439c4f43735a0', 'b8afb89752caebe316225e0323343f0d') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('a7760aac3aea4a53d3c439c4f43735a0', 'b8afb89752caebe316225e0323343f0d') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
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
commit;
