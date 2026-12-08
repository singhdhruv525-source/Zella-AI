-- Rollback of sql/zella_email_switch_on_cutoff.sql: the claim comes back exactly from the archive (the version it was
-- applied to: sql/zella_email_delivery.sql's, or sql/zella_email_emergency_ack.sql's, D-110), the trigger and its function go, and so does the email_live_on_at setting
-- it wrote. Emails it already finished as dry runs stay finished (a dry run is final). Refuses (ROLLBACK_DRIFT) if a
-- function that file made has changed since, or the archived claim is missing or not the version it replaced. Safe to
-- run twice.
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
-- platform_settings is read on the voice path (SCL-4; the backend specialist on #288): dropping the trigger needs ACCESS
-- EXCLUSIVE on it, and every voice read queues behind that request, so each lock below waits at most 300 ms (as
-- sql/rollback/zella_live_switches_rollback.sql does): behind an open reader the rollback stops, changing nothing, and
-- is run again when quiet
set local lock_timeout = '300ms';

do $$
declare a text; v_base text;
  -- this file's claim -> the claim it was applied to
  mine constant jsonb := '{"d8d56fab80f111a35e8df362c1535d74": "37785b054c46bffc72ff418e90846f39",
                           "560018e20d1f11729ecfd80217e098bc": "7d8b8b82c46c970be4c654fcb7903d3b"}';
begin
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_email_switch_on_cutoff') then return; end if;   -- already rolled back
  v_base := mine ->> md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure));
  if v_base is null then
    raise exception 'ROLLBACK_DRIFT: public.zella_claim_platform_emails(integer) has changed since zella_email_switch_on_cutoff.sql';
  end if;
  if to_regprocedure('public.zella_email_live_on_at_trg()') is not null then   -- nested: the definition is read only once it exists
    if md5(pg_get_functiondef(to_regprocedure('public.zella_email_live_on_at_trg()'))) <> '86b8aa537b466dc02cc50163d4d5c50f' then
      raise exception 'ROLLBACK_DRIFT: public.zella_email_live_on_at_trg() has changed since zella_email_switch_on_cutoff.sql';
    end if;
  end if;
  select definition into a from public.zella_function_archive
   where migration = 'zella_email_switch_on_cutoff' and signature = 'public.zella_claim_platform_emails(integer)'
     and definition_md5 = v_base and md5(definition) = v_base;
  if a is null then raise exception 'ROLLBACK_DRIFT: the archived claim is missing or not the version zella_email_switch_on_cutoff.sql replaced'; end if;
  drop trigger if exists zella_email_live_on_at on public.platform_settings;
  drop function if exists public.zella_email_live_on_at_trg();
  execute a;
  delete from public.platform_settings where key = 'email_live_on_at';
  delete from public.zella_function_archive where migration = 'zella_email_switch_on_cutoff';
end $$;
revoke all on function public.zella_claim_platform_emails(integer) from public, anon, authenticated;
grant execute on function public.zella_claim_platform_emails(integer) to service_role;

commit;
