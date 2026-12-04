-- Undoes sql/zella_calendar_link_guard.sql exactly: drops the trigger zella_appointment_link_guard on appointments and
-- its function. No rows change. After it, signed in members can again set an appointment's calendar event id, id and
-- business directly. Each must be absent or exactly the migration's version, otherwise ROLLBACK_DRIFT and nothing
-- changes. Safe to run twice. Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$
begin
  if to_regprocedure('public.zella_appointment_link_guard_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_appointment_link_guard_trg()'))) <> '4959aa3ac921c24f543af38a0617a0e0' then
    raise exception 'ROLLBACK_DRIFT: zella_appointment_link_guard_trg() has changed since the migration';
  end if;
  if to_regclass('public.appointments') is not null and exists (select 1 from pg_trigger where tgrelid = 'public.appointments'::regclass
       and tgname = 'zella_appointment_link_guard' and md5(pg_get_triggerdef(oid)) <> 'd03f90a2717ec025bed705f00f1b3ac4') then
    raise exception 'ROLLBACK_DRIFT: the zella_appointment_link_guard trigger has changed since the migration';
  end if;
end $$;
drop trigger if exists zella_appointment_link_guard on public.appointments;
drop function if exists public.zella_appointment_link_guard_trg();
commit;
