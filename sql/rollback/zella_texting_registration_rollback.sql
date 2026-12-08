-- Undoes sql/zella_texting_registration.sql: drops the two admin functions, and the texting_registrations table when
-- it is empty. When it holds records (registration steps an admin recorded) the table is kept with them (and its
-- read policy), so no record is lost; every change is also in audit_logs (comms.texting_registration). Refuses
-- (ROLLBACK_DRIFT) if a function isn't exactly that file's version, or while sql/zella_texting_sender.sql (which reads
-- the table) is applied, or while sql/zella_email_texting_registration.sql (M9 and M10, its trigger on the table) is
-- applied: dropping the empty table would drop that trigger with it. Runs only at read committed, under the
-- zella_schema_change lock, so it can't run between the email file's checks and its trigger. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the checks, so they read what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; p regprocedure;
begin
  for f in select * from (values
      ('public.zella_admin_texting_registrations(text,uuid,integer,integer)', '85d6da93f03560fb24b89218bbf35ea4'),
      ('public.zella_admin_set_texting_registration(uuid,text,text,text,text)', 'cced591ac6007dddb26ec1ca02f9e0b2')) v(sig, mine) loop
    p := to_regprocedure(f.sig);
    if p is not null and md5(pg_get_functiondef(p)) <> f.mine then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  if to_regprocedure('public.zella_text_sender(uuid)') is not null then
    raise exception 'ROLLBACK_DRIFT: sql/zella_texting_sender.sql is still applied; roll it back first';
  end if;
  if to_regprocedure('public.zella_email_texting_registration_trg()') is not null then
    raise exception 'ROLLBACK_DRIFT: sql/zella_email_texting_registration.sql is still applied (its trigger is on texting_registrations); roll it back first';
  end if;
  drop function if exists public.zella_admin_set_texting_registration(uuid, text, text, text, text);
  drop function if exists public.zella_admin_texting_registrations(text, uuid, integer, integer);
  -- locked first, so no row committed meanwhile is lost; checked in its own step, so a repeat after the drop runs
  if to_regclass('public.texting_registrations') is not null then
    lock table public.texting_registrations in access exclusive mode;
    if not exists (select 1 from public.texting_registrations) then
      drop table public.texting_registrations;
    end if;
  end if;
end $$;
commit;
