-- Rollback of sql/zella_email_industry_updates.sql: drops the M22 triggers on business_industry_updates and business_industry_update_reminders, their functions and the words helper.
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
    "public.zella_email_industry_change_words(uuid)": "311ad42b2dd570df549ef31ffd52931f",
    "public.zella_email_industry_update_trg()": "69649c0d9579f1488441c2e4357100a2",
    "public.zella_email_industry_reminder_trg()": "bebf4c84f721cc17751880e6399d7467"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_industry_updates.sql made', s;
    end if;
  end loop;
  if to_regclass('public.business_industry_updates') is not null then drop trigger if exists zella_email_industry_update on public.business_industry_updates; end if;
  if to_regclass('public.business_industry_update_reminders') is not null then drop trigger if exists zella_email_industry_reminder on public.business_industry_update_reminders; end if;
end $$;
drop function if exists public.zella_email_industry_update_trg();
drop function if exists public.zella_email_industry_reminder_trg();
drop function if exists public.zella_email_industry_change_words(uuid);
commit;
