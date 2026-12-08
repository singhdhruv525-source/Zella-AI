-- Rollback of sql/zella_email_texting_pause.sql: drops the M11 trigger on business_texting_pauses and its function.
-- Queued emails are kept: they are the record of what was (or will be) sent. Refuses (ROLLBACK_DRIFT) if the function
-- has changed since. Roll this back before sql/zella_texting_pause.sql. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_email_texting_pause_trg()": "06507ed3425cf736bdb6c28430622d34"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_texting_pause.sql made', s;
    end if;
  end loop;
  if to_regclass('public.business_texting_pauses') is not null then drop trigger if exists zella_email_texting_pause on public.business_texting_pauses; end if;
end $$;
drop function if exists public.zella_email_texting_pause_trg();
commit;
