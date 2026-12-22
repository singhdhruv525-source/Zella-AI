-- Exact rollback of sql/zella_quarantined_events.sql: the four functions back from zella_function_archive, only over that file's versions
-- (ROLLBACK_DRIFT otherwise), then the job, the three new functions and the table. Refuses with QUARANTINE_NOT_EMPTY while the table holds
-- events: a kept STOP is an opt out someone asked for (NN-8, DB-4). Roll back sql/zella_inbound_text_binding.sql first (it
-- uses the writer; IN_USE otherwise). Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$ declare n bigint; begin
  if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_inbound_text_check') then
    raise exception 'IN_USE: roll back sql/zella_inbound_text_binding.sql first';
  end if;
  if to_regclass('public.quarantined_events') is not null then
    execute 'lock table public.quarantined_events in access exclusive mode';
    execute 'select count(*) from public.quarantined_events' into n;
    if n > 0 then raise exception 'QUARANTINE_NOT_EMPTY: % kept event(s); save them first, with the owner''s approval', n; end if;
  end if;
end $do$;
do $do$ begin
  if to_regnamespace('cron') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_quarantined_events' and signature = 'created: cron zella_quarantine_sweep') then
    perform cron.unschedule('zella_quarantine_sweep');
  end if;
end $do$;
do $do$
declare e record; a record; v_live text;
begin
  for e in select * from (values
      ('public.zella_receive_inbound_email(text,jsonb)', 'd9ab498e48124d06b0f899c1959e1459', '0cd356b322b3e8e9b4aa9c84812a0408'),
      ('public.zella_record_inbound_call(text,text,text,text,timestamp with time zone,timestamp with time zone,integer,text,text,text,text,boolean)', '0433ab15543896cf928ce57e09803140', 'd470d7f1e5fd1311b75c641a6d3a7242'),
      ('public.zella_receive_inbound_sms(text,text,text,text)', 'bebfccdb3557921a25fd7c8b78aa89f1', '1fc7b9ecb9a0e4789d55f7a5fd8f93a4'),
      ('public.zella_erase_customer(uuid,uuid)', '972a3f6cad165091985dcca399d6e217', '25fc9e8fe9a4ccd6db286d193dc1769d')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_quarantined_events' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_quarantined_events';
end $do$;
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_quarantine_sweep()', 'be78289fbbe6a1b1e7f0d526efb29707'),
      ('public.zella_quarantine_erase(uuid,uuid)', '7f494405ddebaae4fb5568073263b013'),
      ('public.zella_quarantine_event(text,text,text,text,text,text,text,uuid,uuid,boolean)', '2b91b899a6a073d4a27f3cbd95dbd1e2')) v(sig, want) loop
    continue when to_regprocedure(e.sig) is null;
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since', e.sig; end if;
    execute format('drop function %s', e.sig);
  end loop;
end $do$;
drop table if exists public.quarantined_events;
commit;
