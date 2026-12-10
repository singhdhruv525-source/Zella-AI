-- Undoes sql/zella_cancellations_job.sql exactly: removes the zella_cancellations_due job, restores
-- zella_process_cancellations() from zella_function_archive and drops zella_cancel_due_batch(integer). Refuses
-- (ROLLBACK_DRIFT) if either function isn't exactly that file's version. Businesses already cancelled stay cancelled.
-- Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare a record; f regprocedure;
begin
  f := to_regprocedure('public.zella_cancel_due_batch(integer)');
  if f is not null then
    if md5(pg_get_functiondef(f)) <> '21fd7824dbfac4f12192e7788456ef64' then
      raise exception 'ROLLBACK_DRIFT: public.zella_cancel_due_batch(integer) has changed since this migration';
    end if;
  end if;
  f := to_regprocedure('public.zella_process_cancellations()');
  if f is not null then
    if md5(pg_get_functiondef(f)) not in ('97d90ad43187f85a09792e7a6a544150', 'b1a22069683d0d849428a79e6488fde1') then
      raise exception 'ROLLBACK_DRIFT: public.zella_process_cancellations() has changed since this migration';
    end if;
  end if;
  if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'zella_cancellations_due') then
    perform cron.unschedule('zella_cancellations_due');
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    for a in select definition from public.zella_function_archive where migration = 'zella_cancellations_job' loop
      execute a.definition;
    end loop;
    delete from public.zella_function_archive where migration = 'zella_cancellations_job';
  end if;
  drop function if exists public.zella_cancel_due_batch(integer);
end $$;
commit;
