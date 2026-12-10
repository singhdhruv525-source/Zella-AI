-- Zella Voice: locations, step 2. The double-booking guard in the database (LO15, DB-9, REQ-APT-ISO-01/02/07): one
-- person or one exclusive resource can't hold two overlapping bookings, at the same location or at two locations of the
-- same business, even when two bookings arrive at the same moment. Different businesses never conflict; different
-- staff, rooms or chairs of one business never conflict.
-- Before this file the only guard was check-then-insert in two triggers (zella_appointment_conflict_guard,
-- zella_resource_guard) under a per-business lock. They stay exactly as they are and still decide every booking; this
-- file adds the constraint underneath them, so a path that skips them can't double-book either.
-- Purpose:
--   1. resource_reservations (tenant owned; REQ-APT-ISO-01): one row per person (the lead staff member and each crew
--      member) and per resource an active appointment holds, with its period [start, end). Composite foreign keys with
--      business_id to appointments, staff_members, resources and locations (TEN-5); the keys (business_id, id) they need
--      are added to those three tables.
--   2. Two exclusion constraints (btree_gist): (business_id =, staff_id =, period &&) and (business_id =, resource_id =,
--      period &&), only for active, exclusive rows not marked overlap_allowed. Resources with capacity above 1 are shared
--      (exclusive = false) and stay counted by zella_resource_free as today (REQ-APT-ISO-08).
--   3. zella_reservation_sync (after insert or update of the booking's time, people, resources or state): rewrites the
--      appointment's rows under the same per-business lock (zella_booking_lock). A row is written only while the booking
--      holds time (zella_appointment_holds_time) and ends in the future, the same rule the existing guards use, so the
--      constraint refuses only what they already refuse. Expired tentative holds of that business are released first. A
--      booking the team placed over another on purpose (the existing allow_overlap path, recorded in conflict_note) is
--      marked overlap_allowed and does not block: that path is unchanged here (see the open question in
--      docs/ARCHITECTURE.md section 26). A constraint refusal is the stable code SLOT_TAKEN (DB-12).
--   4. Existing future bookings get their rows once, here; a booking that already overlaps an earlier one of the same
--      person or resource is marked overlap_allowed (it exists today and is not changed or cancelled). Bookings are not
--      edited.
-- Not covered here: restaurant tables and table combinations (table mode keeps its own guard, zella_tables_free), and
-- businesses with no staff at all (one shared calendar, kept by zella_appointment_conflict_guard).
-- Dependencies: sql/zella_locations.sql (locations, appointments.location_id), zella_booking_lock,
-- zella_appointment_holds_time (live). Creates the btree_gist extension in schema extensions when it is missing.
-- Who can do what after it: nobody writes reservations directly (no grants); members of a business read their own.
-- Version guard (DB-3): sql/zella_locations.sql must be applied; every function here must be absent or exactly this
-- file's (or, for zella_reservation_sync, sql/zella_location_book_anyway.sql's, which is kept). Safe to run twice. Production note: the (business_id, id) keys and the gist indexes are built in the approved
-- window. Verify: tests/location_reservations/run.sh. Rollback: sql/rollback/zella_location_reservations_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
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
  if to_regclass('public.locations') is null or to_regprocedure('public.zella_location_main(uuid)') is null
     or to_regprocedure('public.zella_booking_lock(uuid)') is null
     or to_regprocedure('public.zella_appointment_holds_time(text,text,timestamptz)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_locations.sql first';
  end if;
  if to_regclass('public.resource_reservations') is not null and coalesce(obj_description(to_regclass('public.resource_reservations'), 'pg_class'), '')
       not like 'Zella Voice booking reservations%' then
    raise exception 'VERSION_MISMATCH: a different resource_reservations table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want
       and not (f.sig = 'public.zella_reservation_sync()' and md5(pg_get_functiondef(f.sig::regprocedure)) = 'ace7d7f928ede6c34281ad03f65566a3') then   -- AA17's version
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- the extension, recorded so the rollback removes it only when this file added it
do $$
declare v_made boolean := not exists (select 1 from pg_extension where extname = 'btree_gist');
        v_schema boolean := to_regnamespace('extensions') is null;   -- the schema too, recorded on its own (a schema there before stays)
begin
  if v_made then
    create schema if not exists extensions;
    create extension btree_gist with schema extensions;
  end if;
  if to_regclass('public.resource_reservations') is null then
    perform set_config('zella.loc_made_gist', case when v_made then 'yes' else 'no' end
                         || case when v_made and v_schema then '; extensions schema added here: yes' else '' end, true);
  end if;
end $$;

do $$
declare t text;
begin
  foreach t in array array['appointments', 'staff_members', 'resources'] loop
    if not exists (select 1 from pg_constraint where conname = t || '_business_id_id_key' and conrelid = ('public.' || t)::regclass) then
      execute format('alter table public.%I add constraint %I unique (business_id, id)', t, t || '_business_id_id_key');
      -- marked, so the rollback removes only the keys this file added (a key that was there before stays, DB-4)
      execute format('comment on constraint %I on public.%I is %L', t || '_business_id_id_key', t, 'Zella Voice: added by sql/zella_location_reservations.sql');
    end if;
  end loop;
end $$;

create table if not exists public.resource_reservations (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  appointment_id uuid not null,
  location_id uuid,
  staff_id uuid,
  resource_id uuid,
  period tstzrange not null check (not isempty(period) and lower(period) is not null and upper(period) is not null),
  exclusive boolean not null default true,
  overlap_allowed boolean not null default false,
  hold_expires_at timestamptz,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint resource_reservations_one_holder check (num_nonnulls(staff_id, resource_id) = 1),
  constraint resource_reservations_appointment_fkey foreign key (business_id, appointment_id) references public.appointments (business_id, id) on delete cascade,
  constraint resource_reservations_staff_fkey foreign key (business_id, staff_id) references public.staff_members (business_id, id) on delete cascade,
  constraint resource_reservations_resource_fkey foreign key (business_id, resource_id) references public.resources (business_id, id) on delete cascade,
  constraint resource_reservations_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id),
  constraint resource_reservations_staff_free exclude using gist (business_id with =, staff_id with =, period with &&)
    where (active and exclusive and not overlap_allowed and staff_id is not null),
  constraint resource_reservations_resource_free exclude using gist (business_id with =, resource_id with =, period with &&)
    where (active and exclusive and not overlap_allowed and resource_id is not null)
);
do $$ begin
  if obj_description('public.resource_reservations'::regclass, 'pg_class') is null then
    execute format('comment on table public.resource_reservations is %L',
      'Zella Voice booking reservations: one row per person or resource a booking holds (sql/zella_location_reservations.sql); btree_gist added here: '
      || coalesce(nullif(current_setting('zella.loc_made_gist', true), ''), 'no'));
  end if;
end $$;
-- appointment first: the sync trigger replaces a booking's rows by appointment_id alone
create index if not exists resource_reservations_appointment_idx on public.resource_reservations (appointment_id, business_id);
create index if not exists resource_reservations_staff_idx on public.resource_reservations (business_id, staff_id) where staff_id is not null;
create index if not exists resource_reservations_resource_idx on public.resource_reservations (business_id, resource_id) where resource_id is not null;
create index if not exists resource_reservations_location_idx on public.resource_reservations (business_id, location_id);
create index if not exists resource_reservations_hold_idx on public.resource_reservations (business_id, hold_expires_at) where hold_expires_at is not null and active;
alter table public.resource_reservations enable row level security;
revoke all on table public.resource_reservations from public, anon, authenticated;
grant select on table public.resource_reservations to authenticated;
drop policy if exists resource_reservations_member_read on public.resource_reservations;
-- a member limited to some locations reads only theirs, as for the locations themselves (zella_location_visible); a
-- row with no location (none is written: the fill trigger gives every booking one) only to owners and admins
create policy resource_reservations_member_read on public.resource_reservations for select to authenticated
  using (public.is_business_member(business_id)
         and (public.zella_location_visible(location_id)
              or (location_id is null and public.zella_has_role(business_id, array['owner', 'admin']))));

-- created here unless sql/zella_location_book_anyway.sql already replaced it (running this file again keeps that version)
do $outer$ begin
  if to_regprocedure('public.zella_reservation_sync()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_reservation_sync()'))) = 'ace7d7f928ede6c34281ad03f65566a3' then return; end if;
  execute $sql$
create or replace function public.zella_reservation_sync()
returns trigger language plpgsql security definer set search_path = public as $fn$
declare v_period tstzrange; v_overlap boolean; v_kept_staff uuid[] := '{}'; v_kept_res uuid[] := '{}';
begin
  -- an overlap already kept stays kept, per staff member and per resource, while the booked time is unchanged (a
  -- location-only edit); a holder that wasn't allowed before isn't allowed now
  if tg_op = 'UPDATE' and new.business_id = old.business_id and new.start_time = old.start_time and new.end_time = old.end_time then
    select coalesce(array_agg(r.staff_id) filter (where r.staff_id is not null), '{}'), coalesce(array_agg(r.resource_id) filter (where r.resource_id is not null), '{}')
      into v_kept_staff, v_kept_res
      from public.resource_reservations r where r.appointment_id = new.id and r.overlap_allowed;
  end if;
  delete from public.resource_reservations r where r.appointment_id = new.id;
  if not public.zella_appointment_holds_time(new.status, new.booking_state, new.hold_expires_at) or new.end_time <= now() or new.end_time <= new.start_time then
    return null;
  end if;
  perform public.zella_booking_lock(new.business_id);
  update public.resource_reservations r set active = false
   where r.business_id = new.business_id and r.active and r.hold_expires_at is not null and r.hold_expires_at < now();
  v_period := tstzrange(new.start_time, new.end_time, '[)');
  v_overlap := new.conflict_note is not null;
  begin
    insert into public.resource_reservations (business_id, appointment_id, location_id, staff_id, period, exclusive, overlap_allowed, hold_expires_at)
    select new.business_id, new.id, new.location_id, s, v_period, true, v_overlap or s = any (v_kept_staff),
           case when coalesce(new.booking_state, '') = 'tentative' then new.hold_expires_at end
      from (select new.staff_id as s union select unnest(coalesce(new.crew_staff_ids, '{}'))) x
     where s is not null and exists (select 1 from public.staff_members sm where sm.id = s and sm.business_id = new.business_id);   -- a crew id whose person was deleted holds nothing
    insert into public.resource_reservations (business_id, appointment_id, location_id, resource_id, period, exclusive, overlap_allowed, hold_expires_at)
    select new.business_id, new.id, new.location_id, r.id, v_period, r.capacity <= 1, v_overlap or r.id = any (v_kept_res),
           case when coalesce(new.booking_state, '') = 'tentative' then new.hold_expires_at end
      from public.resources r where r.business_id = new.business_id and r.id = any (coalesce(new.resource_ids, '{}'));
  exception when exclusion_violation then
    raise exception 'SLOT_TAKEN' using detail = 'someone or something in this booking is already booked then', hint = 'Pick another time.';
  end;
  return null;
end $fn$;
$sql$;
end $outer$;
revoke all on function public.zella_reservation_sync() from public, anon, authenticated;
drop trigger if exists zella_reservation_sync on public.appointments;
create trigger zella_reservation_sync after insert or update of business_id, start_time, end_time, staff_id, crew_staff_ids, resource_ids,
  status, booking_state, hold_expires_at, conflict_note, location_id on public.appointments
  for each row execute function public.zella_reservation_sync();

-- existing future bookings, once; an overlap that already exists is kept and marked, never changed
insert into public.resource_reservations (business_id, appointment_id, location_id, staff_id, resource_id, period, exclusive, overlap_allowed, hold_expires_at)
select x.business_id, x.id, x.location_id, x.staff_id, x.resource_id, x.period, x.exclusive,
       -- only an exclusive holder is grandfathered: a shared resource within its capacity is a valid booking, not an overlap
       x.exclusive and (x.conflict_note is not null or exists (
         select 1 from public.appointments o
          where o.business_id = x.business_id and (o.created_at, o.id) < (x.created_at, x.id)
            and public.zella_appointment_holds_time(o.status, o.booking_state, o.hold_expires_at) and o.end_time > now()
            and tstzrange(o.start_time, o.end_time, '[)') && x.period
            and ((x.staff_id is not null and (o.staff_id = x.staff_id or x.staff_id = any (coalesce(o.crew_staff_ids, '{}'))))
              or (x.resource_id is not null and x.resource_id = any (coalesce(o.resource_ids, '{}')))))),
       x.hold_expires_at
  from (
    select a.business_id, a.id, a.created_at, a.location_id, a.conflict_note, h.staff_id, h.resource_id,
           tstzrange(a.start_time, a.end_time, '[)') as period, coalesce(h.exclusive, true) as exclusive,
           case when coalesce(a.booking_state, '') = 'tentative' then a.hold_expires_at end as hold_expires_at
      from public.appointments a
      cross join lateral (
        select s as staff_id, null::uuid as resource_id, true as exclusive from (select a.staff_id as s union select unnest(coalesce(a.crew_staff_ids, '{}'))) p
         where s is not null and exists (select 1 from public.staff_members sm where sm.id = s and sm.business_id = a.business_id)   -- a deleted crew member holds nothing
        union all
        select null, r.id, r.capacity <= 1 from public.resources r where r.business_id = a.business_id and r.id = any (coalesce(a.resource_ids, '{}'))
      ) h
     where public.zella_appointment_holds_time(a.status, a.booking_state, a.hold_expires_at) and a.end_time > now() and a.end_time > a.start_time
       and not exists (select 1 from public.resource_reservations e where e.appointment_id = a.id)
  ) x;

-- how many existing overlaps were kept (for the owner's report; members of the business or businesses.view)
create or replace function public.zella_reservation_conflicts(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not (public.zella_has_role(p_business, array['owner', 'admin', 'manager'])
                                or (public.zella_admin_can('businesses.view') and public.zella_mfa_satisfied())) then
    raise exception 'NOT_ALLOWED';
  end if;
  return jsonb_build_object('business_id', p_business,
    'overlaps_kept', (select count(distinct r.appointment_id) from public.resource_reservations r
                       where r.business_id = p_business and r.active and r.overlap_allowed and upper(r.period) > now()
                         and (r.hold_expires_at is null or r.hold_expires_at >= now())));   -- an expired hold holds no time
end $$;
revoke all on function public.zella_reservation_conflicts(uuid) from public, anon;
grant execute on function public.zella_reservation_conflicts(uuid) to authenticated;

commit;
