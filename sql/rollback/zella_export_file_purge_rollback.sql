-- Zella Voice: undoes sql/zella_export_file_purge.sql: drops zella_export_files_purge_claim, zella_export_files_purge_result,
-- zella_export_files_purge_dispatch, the legal_holds trigger zella_export_files_purge_hold_alert and its function,
-- the export_file_purges queue and the export_file_purge_live setting. Files already deleted stay deleted; exports the
-- claim marked expired stay expired (their end had passed). Refuses (ROLLBACK_DRIFT) if a function changed since, or
-- while the switch is on (turn it off first). Safe to run twice. Runs at read committed only and takes the schema
-- change lock first. With the owner's approval (NN-4, NN-10). Rules: DB-4, NN-10.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_export_files_purge_claim(integer)', 'e2781fdd7018c0047839f70674b1c415'),
      ('public.zella_export_files_purge_result(uuid,uuid,boolean,text)', '8cdd814285fa1a4884375a68292c4a79'),
      ('public.zella_export_files_purge_dispatch(uuid,uuid)', 'df174344c35a0ec7209cec56cfe29de7'),
      ('public.zella_export_files_purge_hold_alert()', '143f23365396b5f13a74d8e702e280be')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', f.sig;
    end if;
  end loop;
  if exists (select 1 from public.platform_settings where key = 'export_file_purge_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_DRIFT: export_file_purge_live is on; turn it off first';
  end if;
end $$;
-- zella_erase_customer_records goes back to D-139 follow up 4's version exactly (f785de115fe38c96957b55c1c64d3684 -> 669aea980d97099aa8dbad174aff1e61), before the queue goes
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer_records(uuid,uuid)');
  known constant jsonb := jsonb_build_object('f785de115fe38c96957b55c1c64d3684', '669aea980d97099aa8dbad174aff1e61');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) x where x.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$
  -- the files of the exports this erasure ended are deleted at once (owner decision D-264, 8 Dec 2026): they go to the
  -- front of the export file purge queue now, only while export_file_purge_live is on (ARC-8; otherwise the claim's
  -- sweep queues them, also ahead of routine items). A queued item already there is moved to the front.
  if coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    insert into public.export_file_purges as q (job_id, business_id, erased, next_attempt_at)
    select j.id, j.business_id, true, now() from public.business_export_jobs j
     where j.business_id = p_business_id and j.status = 'expired'
       and exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                     and a.entity_id = j.id and a.action = 'export.ended_for_erasure')
    on conflict (job_id) do update set erased = true, next_attempt_at = least(q.next_attempt_at, now())
     where q.status = 'queued';
  end if;
end
$function$$o$, ''))) / length($o$
  -- the files of the exports this erasure ended are deleted at once (owner decision D-264, 8 Dec 2026): they go to the
  -- front of the export file purge queue now, only while export_file_purge_live is on (ARC-8; otherwise the claim's
  -- sweep queues them, also ahead of routine items). A queued item already there is moved to the front.
  if coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    insert into public.export_file_purges as q (job_id, business_id, erased, next_attempt_at)
    select j.id, j.business_id, true, now() from public.business_export_jobs j
     where j.business_id = p_business_id and j.status = 'expired'
       and exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                     and a.entity_id = j.id and a.action = 'export.ended_for_erasure')
    on conflict (job_id) do update set erased = true, next_attempt_at = least(q.next_attempt_at, now())
     where q.status = 'queued';
  end if;
end
$function$$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$
  -- the files of the exports this erasure ended are deleted at once (owner decision D-264, 8 Dec 2026): they go to the
  -- front of the export file purge queue now, only while export_file_purge_live is on (ARC-8; otherwise the claim's
  -- sweep queues them, also ahead of routine items). A queued item already there is moved to the front.
  if coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    insert into public.export_file_purges as q (job_id, business_id, erased, next_attempt_at)
    select j.id, j.business_id, true, now() from public.business_export_jobs j
     where j.business_id = p_business_id and j.status = 'expired'
       and exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                     and a.entity_id = j.id and a.action = 'export.ended_for_erasure')
    on conflict (job_id) do update set erased = true, next_attempt_at = least(q.next_attempt_at, now())
     where q.status = 'queued';
  end if;
end
$function$$o$, $n$
end
$function$$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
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
