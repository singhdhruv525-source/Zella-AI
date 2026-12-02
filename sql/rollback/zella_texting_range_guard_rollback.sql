-- Undoes sql/zella_texting_range_guard.sql exactly: restores zella_log_outbound_sms to sql/zella_texting_sender.sql's
-- version (from zella_function_archive), drops the four functions and sms_range_counters (counts only). sms_range_holds
-- is dropped when empty; when it holds records (pauses and who lifted them) it is kept with them, out of use. Texts
-- held by a pause go back to normal sending on their next claim. Refuses (ROLLBACK_DRIFT) if any function isn't exactly
-- that file's version. Run sql/rollback/zella_texting_inbound_rollback.sql first if it was applied after. Safe to run twice.
begin;
do $$
declare f record; p regprocedure; a record;
begin
  for f in select * from (values
      ('public.zella_sms_range(text)', '460b52e9a7ce4ae7b2713070bd14b670'),
      ('public.zella_sms_range_check(text)', '72150743a431f9818585ff5daf16bce0'),
      ('public.zella_admin_sms_range_holds(text,integer,integer)', '32a14aa53ca62162d9e82c290450cc46'),
      ('public.zella_admin_lift_sms_range_hold(uuid,text)', 'ee87b0a17273d3daeab3b94f955d7b93')) v(sig, mine) loop
    p := to_regprocedure(f.sig);
    if p is not null and md5(pg_get_functiondef(p)) <> f.mine then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  p := to_regprocedure('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)');
  if p is not null and md5(pg_get_functiondef(p)) not in ('0759fb9353c5d48364d9f42550ef003f', 'a82822b2f8a9c2e76391c59a84e95a3f', 'cd8574c3645cfd3137b0641806a3ae2c') then
    raise exception 'ROLLBACK_DRIFT: public.zella_log_outbound_sms has changed since this migration';
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    for a in select definition from public.zella_function_archive where migration = 'zella_texting_range_guard' loop
      execute a.definition;
    end loop;
    delete from public.zella_function_archive where migration = 'zella_texting_range_guard';
  end if;
  drop function if exists public.zella_admin_lift_sms_range_hold(uuid, text);
  drop function if exists public.zella_admin_sms_range_holds(text, integer, integer);
  drop function if exists public.zella_sms_range_check(text);
  drop function if exists public.zella_sms_range(text);
  drop table if exists public.sms_range_counters;
  if to_regclass('public.sms_range_holds') is not null and not exists (select 1 from public.sms_range_holds) then
    drop table public.sms_range_holds;
  end if;
end $$;
commit;
