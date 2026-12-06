-- Rollback of sql/zella_email_emergency_ack.sql: drops the M6 trigger on emergency_ack_alerts and its function, and
-- restores zella_claim_platform_emails exactly from the archive (AA34's withdrawal step goes).
-- Queued emails are kept: they are the record of what was (or will be) sent, and the queue holds them without this
-- file. Refuses (ROLLBACK_DRIFT) if a function that file made has changed since. Roll this back before the source
-- migration it needs. Safe to run twice.
begin;
-- read committed only, checked before the lock (CodeAnt P2 on #288): under repeatable read the snapshot would be taken
-- before the lock wait, and the version check below would read a state from before another session's change
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
-- one schema change at a time: sql/zella_email_switch_on_cutoff.sql and sql/zella_email_emergency_ack.sql both replace
-- zella_claim_platform_emails, so each of them and each rollback takes the shared schema change lock before its version
-- check (CodeAnt P2 on #288)
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_email_emergency_ack_trg()": "453765ff82231c52215401fa177a8520"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_emergency_ack.sql made', s;
    end if;
  end loop;
  if to_regprocedure('public.zella_claim_platform_emails(integer)') is not null
     and md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure)) not in ('7d8b8b82c46c970be4c654fcb7903d3b', '37785b054c46bffc72ff418e90846f39') then
    raise exception 'ROLLBACK_DRIFT: zella_claim_platform_emails is not a version zella_email_emergency_ack.sql knows';
  end if;
  if md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure)) = '7d8b8b82c46c970be4c654fcb7903d3b' then
    execute (select definition from public.zella_function_archive where migration = 'zella_email_emergency_ack' and signature = 'public.zella_claim_platform_emails(integer)');
  end if;
  delete from public.zella_function_archive where migration = 'zella_email_emergency_ack';
  if to_regclass('public.emergency_ack_alerts') is not null then drop trigger if exists zella_email_emergency_ack on public.emergency_ack_alerts; end if;
end $$;
drop function if exists public.zella_email_emergency_ack_trg();
commit;
