-- Rollback of sql/zella_email_read_only.sql: unschedules the M1 sweep job, drops the sweep and the index it added. Audit rows stay (DB-13).
-- Queued emails are kept: they are the record of what was (or will be) sent, and the queue holds them without this
-- file. Refuses (ROLLBACK_DRIFT) if a function that file made has changed since. Roll this back before the source
-- migration it needs. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $zlock$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $zlock$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_email_read_only_sweep()": "3241a76194b448b48e3b9c4631b7c092"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_read_only.sql made', s;
    end if;
  end loop;
  if exists (select 1 from pg_namespace where nspname = 'cron') and exists (select 1 from cron.job where jobname = 'zella_email_read_only_sweep') then
    perform cron.unschedule('zella_email_read_only_sweep');
  end if;
end $$;
drop function if exists public.zella_email_read_only_sweep();
drop index if exists public.subscriptions_past_due_since_idx;
commit;
