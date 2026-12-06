-- Zella Voice: undoes sql/zella_erase_customer_export_copies.sql exactly: zella_erase_customer_records goes back to
-- follow up 1's version, with its owner and grants. No row changes. Refuses (ROLLBACK_DRIFT) if it changed since; safe to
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
  if not (jsonb_build_object('aaf1742af60473a1890c423ce71e1cb8', '4e2b72fb2e4109e37d42954571595e7f') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('aaf1742af60473a1890c423ce71e1cb8', '4e2b72fb2e4109e37d42954571595e7f')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('aaf1742af60473a1890c423ce71e1cb8', '4e2b72fb2e4109e37d42954571595e7f') ? v then
    if (length(d) - length(replace(d, $o$
  -- copies in business exports (D-139 follow up 2), for exports that can hold the customer (made after they existed):
  -- a ready export ends now, so no new download link is issued; an export being made drops its copies of the tables and starts
  -- again from the erased data. Both are audited, without personal data.
  -- The business's live exports are locked first: a worker copying a table (zella_export_rows) holds a key share lock on
  -- its job through business_export_tables' foreign key, so this waits for that copy to commit and the statements
  -- below see and drop it; a copy that starts later waits for the erasure and reads the erased data.
  perform 1 from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('ready', 'approved', 'running') for update;
  with ended as (
    update public.business_export_jobs j set status = 'expired', expires_at = now()
     where j.business_id = p_business_id and j.status = 'ready' and (j.expires_at is null or j.expires_at > now())
       and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
    returning j.id)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.ended_for_erasure', 'business_export', ended.id, jsonb_build_object('reason', 'customer_erased') from ended;
  with restarted as (
    update public.business_export_jobs j set status = 'approved', claim_token = null, claimed_at = null, progress = '{}'::jsonb
     where j.business_id = p_business_id and j.status in ('approved', 'running')
       and exists (select 1 from public.business_export_tables t where t.job_id = j.id)
    returning j.id)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.restarted_for_erasure', 'business_export', restarted.id, jsonb_build_object('reason', 'customer_erased') from restarted;
  delete from public.business_export_tables t using public.business_export_jobs j
   where j.id = t.job_id and j.business_id = p_business_id and j.status = 'approved';
end
$function$$o$, ''))) / length($o$
  -- copies in business exports (D-139 follow up 2), for exports that can hold the customer (made after they existed):
  -- a ready export ends now, so no new download link is issued; an export being made drops its copies of the tables and starts
  -- again from the erased data. Both are audited, without personal data.
  -- The business's live exports are locked first: a worker copying a table (zella_export_rows) holds a key share lock on
  -- its job through business_export_tables' foreign key, so this waits for that copy to commit and the statements
  -- below see and drop it; a copy that starts later waits for the erasure and reads the erased data.
  perform 1 from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('ready', 'approved', 'running') for update;
  with ended as (
    update public.business_export_jobs j set status = 'expired', expires_at = now()
     where j.business_id = p_business_id and j.status = 'ready' and (j.expires_at is null or j.expires_at > now())
       and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
    returning j.id)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.ended_for_erasure', 'business_export', ended.id, jsonb_build_object('reason', 'customer_erased') from ended;
  with restarted as (
    update public.business_export_jobs j set status = 'approved', claim_token = null, claimed_at = null, progress = '{}'::jsonb
     where j.business_id = p_business_id and j.status in ('approved', 'running')
       and exists (select 1 from public.business_export_tables t where t.job_id = j.id)
    returning j.id)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.restarted_for_erasure', 'business_export', restarted.id, jsonb_build_object('reason', 'customer_erased') from restarted;
  delete from public.business_export_tables t using public.business_export_jobs j
   where j.id = t.job_id and j.business_id = p_business_id and j.status = 'approved';
end
$function$$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$
  -- copies in business exports (D-139 follow up 2), for exports that can hold the customer (made after they existed):
  -- a ready export ends now, so no new download link is issued; an export being made drops its copies of the tables and starts
  -- again from the erased data. Both are audited, without personal data.
  -- The business's live exports are locked first: a worker copying a table (zella_export_rows) holds a key share lock on
  -- its job through business_export_tables' foreign key, so this waits for that copy to commit and the statements
  -- below see and drop it; a copy that starts later waits for the erasure and reads the erased data.
  perform 1 from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('ready', 'approved', 'running') for update;
  with ended as (
    update public.business_export_jobs j set status = 'expired', expires_at = now()
     where j.business_id = p_business_id and j.status = 'ready' and (j.expires_at is null or j.expires_at > now())
       and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
    returning j.id)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.ended_for_erasure', 'business_export', ended.id, jsonb_build_object('reason', 'customer_erased') from ended;
  with restarted as (
    update public.business_export_jobs j set status = 'approved', claim_token = null, claimed_at = null, progress = '{}'::jsonb
     where j.business_id = p_business_id and j.status in ('approved', 'running')
       and exists (select 1 from public.business_export_tables t where t.job_id = j.id)
    returning j.id)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select p_business_id, auth.uid(), 'export.restarted_for_erasure', 'business_export', restarted.id, jsonb_build_object('reason', 'customer_erased') from restarted;
  delete from public.business_export_tables t using public.business_export_jobs j
   where j.id = t.job_id and j.business_id = p_business_id and j.status = 'approved';
end
$function$$o$, $n$
end
$function$$n$);
    if md5(d) <> jsonb_build_object('aaf1742af60473a1890c423ce71e1cb8', '4e2b72fb2e4109e37d42954571595e7f') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('aaf1742af60473a1890c423ce71e1cb8', '4e2b72fb2e4109e37d42954571595e7f') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;
commit;
