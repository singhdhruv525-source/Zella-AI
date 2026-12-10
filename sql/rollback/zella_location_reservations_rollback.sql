-- Rollback of sql/zella_location_reservations.sql: drops the sync trigger, the two functions and resource_reservations
-- (rows derived from the bookings, which are untouched), the (business_id, id) keys added to appointments,
-- staff_members and resources, and btree_gist when that file added it. Bookings are never changed or deleted (DB-4):
-- the two booking guards that decided before still decide after.
-- Refuses, changing nothing: ROLLBACK_DRIFT when a function has changed since; ROLLBACK_ORDER when a later locations
-- file is still applied. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- appointments and staff_members carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_reservation_sync()": "f459d80fa37ca49454d68a8b4b5a59b5",
    "public.zella_reservation_conflicts(uuid)": "6abef45cc528b4eab3f7bf37abfa650b"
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
declare t text; v_c text := coalesce(obj_description(to_regclass('public.resource_reservations'), 'pg_class'), '');
  v_drop_gist boolean := v_c like '%btree_gist added here: yes%'; v_drop_schema boolean := v_c like '%extensions schema added here: yes%';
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
  -- the extensions schema only when that file made it and nothing else is in it now
  if v_drop_schema and to_regnamespace('extensions') is not null
     and not exists (select 1 from pg_class where relnamespace = 'extensions'::regnamespace)
     and not exists (select 1 from pg_proc where pronamespace = 'extensions'::regnamespace)
     and not exists (select 1 from pg_type where typnamespace = 'extensions'::regnamespace)
     and not exists (select 1 from pg_depend where refobjid = 'extensions'::regnamespace and deptype = 'n' and classid <> 'pg_namespace'::regclass) then
    drop schema extensions;
  end if;
end $$;

commit;
