-- Rollback of sql/zella_email_texting_registration.sql: drops the M9 and M10 trigger on texting_registrations and its function.
-- Queued emails are kept: they are the record of what was (or will be) sent, and the queue holds them without this
-- file. Refuses (ROLLBACK_DRIFT) if a function that file made has changed since. Roll this back before the source
-- migration it needs. Runs only at read committed, under the zella_schema_change lock. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_email_texting_registration_trg()": "9cd23b7d0fcc537338e124f34f1ab274"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_texting_registration.sql made', s;
    end if;
  end loop;
  if to_regclass('public.texting_registrations') is not null then drop trigger if exists zella_email_texting_registration on public.texting_registrations; end if;
end $$;
drop function if exists public.zella_email_texting_registration_trg();
commit;
