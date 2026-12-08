-- Zella Voice: the time zone an appointment's reminders and contact hours use (REQ-LOC-07, DB-10, COM-3).
-- One function, the one place this is decided (ARC-7): zella_appointment_time_zone(appointment) returns the time zone
-- of the appointment's location when one is set for that location (location_settings time_zone), otherwise the
-- business's (businesses.timezone). An appointment without a location uses the business's. Built on
-- zella_location_effective (sql/zella_locations.sql), so "same as the business" means exactly that.
-- Nothing calls it yet: the business-level reminder planner is on another branch (PR #168, claude/timezones-reminders);
-- it calls this function when the two are merged. Until then no reminder time changes.
-- Server only (reminder planners and workers run as the server): no grant to signed in or signed out users.
-- Version guard (DB-3): the function must be absent or exactly this file's. Safe to run twice.
-- Verify: tests/location_time_zone/run.sh. Rollback: sql/rollback/zella_location_time_zone_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_appointment_time_zone(uuid)": "5a1e9fb1bba3941d4b3dcd76274f24d1"
  }';
begin
  if to_regprocedure('public.zella_location_effective(uuid,text)') is null then raise exception 'VERSION_MISMATCH: apply sql/zella_locations.sql first'; end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_appointment_time_zone(p_appointment uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(case when a.location_id is not null then public.zella_location_effective(a.location_id, 'time_zone') #>> '{}' end, b.timezone)
    from public.appointments a join public.businesses b on b.id = a.business_id
   where a.id = p_appointment;
$$;
revoke all on function public.zella_appointment_time_zone(uuid) from public, anon, authenticated;
grant execute on function public.zella_appointment_time_zone(uuid) to service_role;

commit;
