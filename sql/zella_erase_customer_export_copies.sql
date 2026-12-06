-- Zella Voice: erasing a customer also reaches the copies of them in business exports (owner decision D-139, follow
-- up 2; PRV-5). Stacked on sql/zella_erase_customer_call_metadata.sql (D-139 follow up 1).
--
-- PURPOSE: a whole business export (sql/zella_business_export.sql) copies every table into business_export_rows while it
-- is made, and writes files into the private business-exports bucket, downloadable for 7 days. An erased customer stayed
-- in both.
-- WHAT (zella_erase_customer_records only, for exports of the erasing business that can hold the customer, that is made
-- after the customer existed):
--   1. A ready export ends now: status expired, expires_at now, so no new download link is issued and it leaves the
--      admin page (which offers a new export). A link issued before is a signed storage URL: it can't be revoked and
--      works until its own expiry (at most the export's 7 days), unless the export's files are deleted
--      (sql/zella_export_file_purge.sql, PR #700, behind export_file_purge_live, off). The owner decides that window. Audited as export.ended_for_erasure.
--   2. The business's live exports are locked first (FOR UPDATE), so a copy a worker is making right now
--      (zella_export_rows, which holds a key share lock on its job through business_export_tables) commits first and is
--      dropped below, and a copy that starts later waits and reads the erased data (found by review).
--   3. An export being made (approved or running with copies taken) drops its copies (business_export_tables and, by
--      cascade, business_export_rows) and goes back to approved with no claim and no progress, so the worker makes it again
--      from the erased data; a worker still running gets NOT_THIS_CLAIM on its next call and stops. Audited as
--      export.restarted_for_erasure. The audit records hold no personal data.
--   Not done here: deleting the files already stored in the business-exports bucket. No clean up exists for that bucket
--   (expired exports keep their files today); it is listed as a follow up in docs/admin/DEPLOY_ORDER.md.
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 1's version 4e2b72fb2e4109e37d42954571595e7f
-- (-> aaf1742af60473a1890c423ce71e1cb8) or this file's; otherwise VERSION_MISMATCH and nothing changes.
-- ORDER: right after sql/zella_erase_customer_call_metadata.sql. Runs at read committed only, after the schema change
-- lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged.
-- TESTS: tests/erase_customer_export_copies/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_export_copies_rollback.sql restores the function exactly; run it
-- before follow up 1's rollback. Exports ended or restarted in between stay so. DEPLOY: database only, owner's approval (NN-4).
-- Rules: PRV-5, TEN-1, TEN-7, DB-1 to DB-4, DB-13, QA-3. Owner decision: D-139.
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
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('4e2b72fb2e4109e37d42954571595e7f', 'aaf1742af60473a1890c423ce71e1cb8') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('4e2b72fb2e4109e37d42954571595e7f', 'aaf1742af60473a1890c423ce71e1cb8')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('4e2b72fb2e4109e37d42954571595e7f', 'aaf1742af60473a1890c423ce71e1cb8') ? v then
    if (length(d) - length(replace(d, $o$
end
$function$$o$, ''))) / length($o$
end
$function$$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$
end
$function$$o$, $n$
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
$function$$n$);
    if md5(d) <> jsonb_build_object('4e2b72fb2e4109e37d42954571595e7f', 'aaf1742af60473a1890c423ce71e1cb8') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('4e2b72fb2e4109e37d42954571595e7f', 'aaf1742af60473a1890c423ce71e1cb8') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;
commit;
