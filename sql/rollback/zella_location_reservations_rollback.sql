-- Rollback of sql/zella_location_reservations.sql: drops the sync trigger, the two functions and resource_reservations
-- (rows derived from the bookings, which are untouched), the (business_id, id) keys added to appointments,
-- staff_members and resources, and btree_gist when that file added it. Bookings are never changed or deleted (DB-4):
-- the two booking guards that decided before still decide after.
-- Refuses, changing nothing: ROLLBACK_DRIFT when a function has changed since; ROLLBACK_ORDER when a later locations
-- file is still applied. Safe to run twice.
begin;

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_reservation_sync()": "0cb5c77d72167a00717c60597376d14f",
    "public.zella_reservation_conflicts(uuid)": "8e9ee3853e3eeb926be6a9cb2fb7900f"
  }';
begin
  if to_regclass('public.location_requests') is not null or to_regclass('public.location_go_live_checks') is not null
     or to_regclass('public.book_anyway_uses') is not null then
    raise exception 'ROLLBACK_ORDER: roll back the later locations files first';
  end if;
  if to_regclass('public.staff_locations') is not null then   -- it uses the staff_members (business_id, id) key
    raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_screens.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_reservations.sql', f.sig;
    end if;
  end loop;
end $$;

do $$
declare t text; v_drop_gist boolean := coalesce(obj_description(to_regclass('public.resource_reservations'), 'pg_class'), '') like '%btree_gist added here: yes';
begin
  drop trigger if exists zella_reservation_sync on public.appointments;
  drop function if exists public.zella_reservation_sync();
  drop function if exists public.zella_reservation_conflicts(uuid);
  drop table if exists public.resource_reservations;
  foreach t in array array['appointments', 'staff_members', 'resources'] loop   -- only the keys that file added
    if exists (select 1 from pg_constraint where conname = t || '_business_id_id_key' and conrelid = ('public.' || t)::regclass
                and obj_description(oid, 'pg_constraint') = 'Zella Voice: added by sql/zella_location_reservations.sql') then
      execute format('alter table public.%I drop constraint %I', t, t || '_business_id_id_key');
    end if;
  end loop;
  if v_drop_gist then drop extension if exists btree_gist; end if;
end $$;

commit;
