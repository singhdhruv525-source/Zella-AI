-- Undoes sql/zella_reminder_retry_wait.sql exactly: the work envelope completion
-- zella_complete_reminder(uuid, uuid, text, boolean, text) goes back to sql/zella_envelope_reminders.sql's version
-- (md5(pg_get_functiondef) 2e2ebb809de474f6d3a08eb94311081d, from zella_function_archive) with its grants, and
-- zella_complete_reminder(uuid, uuid, text, boolean, text, integer) is dropped. No rows change. Every failed reminder
-- then waits 10 minutes again.
-- Roll the Email Sender and SMS Sender workflows back first (to the versions without p_retry_in_minutes): after this
-- file, a request
-- that sends it would find no function.
-- Both functions must be exactly the migration's versions, or already the envelope's, otherwise ROLLBACK_DRIFT and
-- nothing changes. Runs at read committed under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s5 constant text := 'public.zella_complete_reminder(uuid,uuid,text,boolean,text)';
        s6 constant text := 'public.zella_complete_reminder(uuid,uuid,text,boolean,text,integer)'; h text; a record;
begin
  if to_regprocedure(s5) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s5; end if;
  h := md5(pg_get_functiondef(s5::regprocedure));
  if h = '2e2ebb809de474f6d3a08eb94311081d' and to_regprocedure(s6) is null then return; end if;   -- not applied, or already rolled back
  if h <> '7025088afd7ce58a262d91bd63a69960' then
    raise exception 'ROLLBACK_DRIFT: % has changed since this migration (%)', s5, h;
  end if;
  if to_regprocedure(s6) is not null and md5(pg_get_functiondef(s6::regprocedure)) <> '25b476c429805101d0a146629cbc4e73' then
    raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s6;
  end if;
  select * into a from public.zella_function_archive where migration = 'zella_reminder_retry_wait' and signature = s5;
  if not found or a.definition_md5 <> '2e2ebb809de474f6d3a08eb94311081d' or md5(a.definition) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: the archived envelope completion is missing or changed';
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(s5::regprocedure)) <> '2e2ebb809de474f6d3a08eb94311081d' then
    raise exception 'ROLLBACK_DRIFT: % was not restored exactly', s5;
  end if;
  drop function if exists public.zella_complete_reminder(uuid, uuid, text, boolean, text, integer);
  revoke all on function public.zella_complete_reminder(uuid, uuid, text, boolean, text) from public, anon, authenticated;
  grant execute on function public.zella_complete_reminder(uuid, uuid, text, boolean, text) to service_role;
  delete from public.zella_function_archive where migration = 'zella_reminder_retry_wait';
end $$;
commit;
