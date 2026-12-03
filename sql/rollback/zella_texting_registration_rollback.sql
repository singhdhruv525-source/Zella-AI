-- Undoes sql/zella_texting_registration.sql: drops the two admin functions, and the texting_registrations table when
-- it is empty. When it holds records (registration steps an admin recorded) the table is kept with them (and its
-- read policy), so no record is lost; every change is also in audit_logs (comms.texting_registration). Refuses
-- (ROLLBACK_DRIFT) if a function isn't exactly that file's version, or while sql/zella_texting_sender.sql (which reads
-- the table) is applied. Safe to run twice.
begin;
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
