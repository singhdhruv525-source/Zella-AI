-- Zella Voice: undoes sql/zella_export_file_purge.sql: drops zella_export_files_purge_claim, zella_export_files_purge_result,
-- zella_export_files_purge_dispatch, the legal_holds trigger zella_export_files_purge_hold_alert and its function,
-- the export_file_purges queue and the export_file_purge_live setting. Files already deleted stay deleted; exports the
-- claim marked expired stay expired (their end had passed). Refuses (ROLLBACK_DRIFT) if a function changed since.
-- REFUSED (ROLLBACK_BLOCKED, nothing changes; found by review): while the switch is on (turn it off first), and while an
-- export that held an erased customer is still owed the deletion of its files (an erased item in the queue, not done,
-- or one recorded only in the audit log while the switch was off whose files are still stored; CodeAnt on #700):
-- dropping the queue would lose that record, or the only path that deletes them. Let the worker finish them first (turn the switch on until they are done),
-- or roll forward. The queue is locked in exclusive mode first for the short transaction, and every lock waits at most
-- 2 seconds (AI-12). Safe to run twice. Runs at read committed only and takes the schema
-- change lock first. With the owner's approval (NN-4, NN-10). Rules: DB-4, NN-10.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$ begin
  if to_regclass('public.export_file_purges') is not null then
    execute 'lock table public.export_file_purges in exclusive mode';
    if exists (select 1 from public.export_file_purges where erased and status <> 'done') then
      raise exception 'ROLLBACK_BLOCKED: % export(s) that held an erased customer still have files to delete (D-264); let the worker finish them, then run it again',
        (select count(*) from public.export_file_purges where erased and status <> 'done');
    end if;
  end if;
  -- an export recorded for an erased customer while the switch was off is only in audit_logs, never queued: while its
  -- files are still stored, dropping the queue would drop the only path that deletes them (CodeAnt on #700)
  if exists (select 1 from public.business_export_jobs j
              where exists (select 1 from public.audit_logs a where a.entity_type = 'business_export' and a.entity_id = j.id
                              and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'))
                and exists (select 1 from storage.objects o where o.bucket_id = 'business-exports' and o.name like j.id::text || '/%')) then
    raise exception 'ROLLBACK_BLOCKED: an export that held an erased customer still has stored files (recorded while the switch was off; D-264); turn the switch on until the worker has deleted them, then run it again';
  end if;
end $$;
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_export_files_purge_claim(integer)', 'd982c04ffb9871bcf33f56aa5596ef98'),
      ('public.zella_export_files_purge_result(uuid,uuid,boolean,text)', '8cdd814285fa1a4884375a68292c4a79'),
      ('public.zella_export_files_purge_dispatch(uuid,uuid)', 'df174344c35a0ec7209cec56cfe29de7'),
      ('public.zella_export_files_purge_hold_alert()', '143f23365396b5f13a74d8e702e280be')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', f.sig;
    end if;
  end loop;
  if exists (select 1 from public.platform_settings where key = 'export_file_purge_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_BLOCKED: export_file_purge_live is on; turn it off first';
  end if;
end $$;
-- zella_erase_customer_records goes back to D-139 follow up 4's version exactly (bbe17e9c3ca45a9aa59288a3e15346d7 -> 71910c4dab40284f1dbbcc2f47b99831), before the queue goes
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer_records(uuid,uuid)');
  known constant jsonb := jsonb_build_object('bbe17e9c3ca45a9aa59288a3e15346d7', '71910c4dab40284f1dbbcc2f47b99831');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) x where x.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$
  -- the files of the exports that held this customer go to the front of the export file purge queue (owner decision
  -- D-264, 8 Dec 2026), and are deleted on the worker's next timed run, first in its batch. Those this erasure ended
  -- (follow up 2), and those already ended before it (expired by time, or failed) that were made after the customer
  -- existed and whose files are not deleted yet (found by review): each of those is recorded
  -- (export.erasure_files_due, no personal data), so the claim's sweep puts it ahead too while the switch is off.
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  select p_business_id, 'export.erasure_files_due', 'business_export', j.id, jsonb_build_object('reason', 'customer_erased')
    from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('expired', 'failed')
     and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
     and not exists (select 1 from public.export_file_purges q where q.job_id = j.id and q.status = 'done')
     and not exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                      and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'));
  -- queued now, only while export_file_purge_live is on (ARC-8). An item already queued, or failed and waiting for its
  -- retry, is moved to the front, its wait reset (found by review)
  if coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    insert into public.export_file_purges as q (job_id, business_id, erased, next_attempt_at)
    select j.id, j.business_id, true, now() from public.business_export_jobs j
     where j.business_id = p_business_id and j.status in ('expired', 'failed')
       and exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                     and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'))
    on conflict (job_id) do update set erased = true, next_attempt_at = now()
     where q.status in ('queued', 'failed');
  end if;
end
$function$$o$, ''))) / length($o$
  -- the files of the exports that held this customer go to the front of the export file purge queue (owner decision
  -- D-264, 8 Dec 2026), and are deleted on the worker's next timed run, first in its batch. Those this erasure ended
  -- (follow up 2), and those already ended before it (expired by time, or failed) that were made after the customer
  -- existed and whose files are not deleted yet (found by review): each of those is recorded
  -- (export.erasure_files_due, no personal data), so the claim's sweep puts it ahead too while the switch is off.
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  select p_business_id, 'export.erasure_files_due', 'business_export', j.id, jsonb_build_object('reason', 'customer_erased')
    from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('expired', 'failed')
     and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
     and not exists (select 1 from public.export_file_purges q where q.job_id = j.id and q.status = 'done')
     and not exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                      and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'));
  -- queued now, only while export_file_purge_live is on (ARC-8). An item already queued, or failed and waiting for its
  -- retry, is moved to the front, its wait reset (found by review)
  if coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    insert into public.export_file_purges as q (job_id, business_id, erased, next_attempt_at)
    select j.id, j.business_id, true, now() from public.business_export_jobs j
     where j.business_id = p_business_id and j.status in ('expired', 'failed')
       and exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                     and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'))
    on conflict (job_id) do update set erased = true, next_attempt_at = now()
     where q.status in ('queued', 'failed');
  end if;
end
$function$$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$
  -- the files of the exports that held this customer go to the front of the export file purge queue (owner decision
  -- D-264, 8 Dec 2026), and are deleted on the worker's next timed run, first in its batch. Those this erasure ended
  -- (follow up 2), and those already ended before it (expired by time, or failed) that were made after the customer
  -- existed and whose files are not deleted yet (found by review): each of those is recorded
  -- (export.erasure_files_due, no personal data), so the claim's sweep puts it ahead too while the switch is off.
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  select p_business_id, 'export.erasure_files_due', 'business_export', j.id, jsonb_build_object('reason', 'customer_erased')
    from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('expired', 'failed')
     and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
     and not exists (select 1 from public.export_file_purges q where q.job_id = j.id and q.status = 'done')
     and not exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                      and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'));
  -- queued now, only while export_file_purge_live is on (ARC-8). An item already queued, or failed and waiting for its
  -- retry, is moved to the front, its wait reset (found by review)
  if coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    insert into public.export_file_purges as q (job_id, business_id, erased, next_attempt_at)
    select j.id, j.business_id, true, now() from public.business_export_jobs j
     where j.business_id = p_business_id and j.status in ('expired', 'failed')
       and exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                     and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'))
    on conflict (job_id) do update set erased = true, next_attempt_at = now()
     where q.status in ('queued', 'failed');
  end if;
end
$function$$o$, $n$
end
$function$$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
end $zdo$;

-- the queue leaves zella_export_left_out's list again
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_left_out()');
  known constant jsonb := jsonb_build_object('54d8b9985e8ab4a8df3bd9e401f1c05b', '5ccd91c7ae5c29c98d1f3147a3a3729c',
    '1f396ffce4e6d2db9559f41c7259276c', '99e1f67b5e74632b79600f036950ddb3',
    '2eafec2a063e8797985d36dfe751f32b', 'd9da95162b4eaafc473479e67ea216a1', '6f736a8eca7d1ac2428de9605f6f6222', '4e1474fad633b1a90b2790a0fc48496f');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_export_left_out() is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) x where x.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_export_left_out() is not a version this file was written for'; end if;
  d := replace(d, $o$'discount_approvals', 'export_file_purges',$o$, $n$'discount_approvals',$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_export_left_out() definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_export_left_out() differs'; end if;
end $zdo$;

set local client_min_messages = warning;
drop function if exists public.zella_export_files_purge_claim(integer);
drop function if exists public.zella_export_files_purge_result(uuid, uuid, boolean, text);
drop trigger if exists zella_export_files_purge_hold_alert on public.legal_holds;
drop function if exists public.zella_export_files_purge_hold_alert();
drop function if exists public.zella_export_files_purge_dispatch(uuid, uuid);
drop table if exists public.export_file_purges;
delete from public.platform_settings where key = 'export_file_purge_live';
commit;
