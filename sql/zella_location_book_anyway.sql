-- Zella Voice: "book anyway" is off by default (owner decision AA17, 2 Dec 2026; DB-9, REQ-APT-ISO-06, SEC-18).
-- Before this file any member who can edit could book over another appointment (metadata.allow_overlap, honoured by
-- zella_appointment_conflict_guard), and resource_reservations let such a booking through (overlap_allowed when a
-- conflict note existed).
-- After it:
--   1. business_book_anyway: a business listed here lets its team book over another appointment. Only the business's
--      owner turns it on or off (zella_book_anyway_set, a reason, audited: booking.book_anyway_on / _off). No platform
--      path: the owner decided only the business owner may.
--   2. While it is off, the flag is removed before the existing conflict guard reads it (trigger
--      zella_appointment_book_anyway, which fires before zella_appointment_conflict_guard), so the booking is checked
--      like any other and an overlap is SLOT_TAKEN. zella_appointment_conflict_guard itself is not changed.
--   3. While it is on, each use the conflict guard accepts is recorded in book_anyway_uses: who, when, which booking and
--      the time and staff member it was placed at (zella_book_anyway_record, after the write). Read with
--      zella_book_anyway_uses(business) (owner and admins).
--   4. zella_reservation_sync (sql/zella_location_reservations.sql) is replaced by exact text replacement: a
--      reservation may overlap only when a recorded use matches the booking's current time and staff member. Moving
--      the booking later is checked again. Overlaps that existed before this file are recorded once as uses with no
--      person (kind existing), so they stay as they are and nothing is cancelled.
-- Version guard (DB-3): zella_reservation_sync must be sql/zella_location_reservations.sql's version (md5) or this
-- file's; it is archived first. New functions must be absent or this file's. Safe to run twice.
-- Verify: tests/location_book_anyway/run.sh. Rollback: sql/rollback/zella_location_book_anyway_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- appointments and businesses carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record; d text;
  owned constant jsonb := '{
    "public.zella_book_anyway_trg()": "51119fcdcd435a253f5c410670f7b496",
    "public.zella_book_anyway_record()": "cc9dc4ee96bce8c3756dafcc09e5357b",
    "public.zella_book_anyway_set(uuid,boolean,text)": "0a25f99aab623b3ccc8918ebedd96dcb",
    "public.zella_book_anyway_uses(uuid,integer)": "6e50b73c275df862c6882ab7c8903949"
  }';
begin
  if to_regclass('public.resource_reservations') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_reservation_sync()') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_reservations.sql first';
  end if;
  d := pg_get_functiondef('public.zella_reservation_sync()'::regprocedure);
  if md5(d) not in ('f459d80fa37ca49454d68a8b4b5a59b5', 'ace7d7f928ede6c34281ad03f65566a3') then
    raise exception 'VERSION_MISMATCH: zella_reservation_sync is not a version this file was written for';
  end if;
  if md5(d) = 'f459d80fa37ca49454d68a8b4b5a59b5' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_location_book_anyway', 'public.zella_reservation_sync()', d, md5(d)) on conflict (migration, signature) do nothing;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create table if not exists public.business_book_anyway (
  business_id uuid primary key references public.businesses (id) on delete cascade,
  reason text not null check (length(reason) between 3 and 300),
  enabled_by uuid not null,
  enabled_at timestamptz not null default now()
);
comment on table public.business_book_anyway is 'Zella Voice businesses whose owner lets the team book over another appointment (AA17, sql/zella_location_book_anyway.sql)';
alter table public.business_book_anyway enable row level security;
revoke all on table public.business_book_anyway from public, anon, authenticated;

create table if not exists public.book_anyway_uses (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  appointment_id uuid not null,
  staff_id uuid,
  start_time timestamptz not null,
  end_time timestamptz not null,
  kind text not null default 'used' check (kind in ('used', 'existing')),
  used_by uuid,
  used_at timestamptz not null default now(),
  superseded_at timestamptz,
  constraint book_anyway_uses_appointment_fkey foreign key (business_id, appointment_id) references public.appointments (business_id, id) on delete cascade,
  constraint book_anyway_uses_person check ((kind = 'used') = (used_by is not null))
);
comment on table public.book_anyway_uses is 'Zella Voice each booking placed over another, who and when (AA17, sql/zella_location_book_anyway.sql)';
create index if not exists book_anyway_uses_appointment_idx on public.book_anyway_uses (business_id, appointment_id);
create index if not exists book_anyway_uses_recent_idx on public.book_anyway_uses (business_id, used_at desc);
alter table public.book_anyway_uses enable row level security;
revoke all on table public.book_anyway_uses from public, anon, authenticated;

-- before the conflict guard (trigger names fire in alphabetical order: book_anyway < conflict_guard)
create or replace function public.zella_book_anyway_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(new.metadata ? 'allow_overlap', false) then return new; end if;
  -- off, or anything but the JSON boolean true (the guard would read "true", TRUE, t, yes, on or 1 as true too): checked
  -- like any other booking
  if not exists (select 1 from public.business_book_anyway where business_id = new.business_id)
     or (new.metadata -> 'allow_overlap') is distinct from 'true'::jsonb then
    new.metadata := new.metadata - 'allow_overlap';
    return new;
  end if;
  perform set_config('zella.book_anyway_ids', coalesce(nullif(current_setting('zella.book_anyway_ids', true), ''), '') || new.id::text || ',', true);
  return new;
end $$;
revoke all on function public.zella_book_anyway_trg() from public, anon, authenticated;
drop trigger if exists zella_appointment_book_anyway on public.appointments;
create trigger zella_appointment_book_anyway before insert or update on public.appointments for each row execute function public.zella_book_anyway_trg();

-- after the write, before zella_reservation_sync (book_anyway_record < reservation_sync): record a use the guard accepted
create or replace function public.zella_book_anyway_record()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- moved to another time or person: an earlier use no longer counts (kept, marked superseded), so moving back later
  -- gives no exemption without a new override; a location only change keeps it
  if tg_op = 'UPDATE' and (new.start_time, new.end_time, new.staff_id) is distinct from (old.start_time, old.end_time, old.staff_id) then
    update public.book_anyway_uses set superseded_at = now()
     where business_id = new.business_id and appointment_id = new.id and superseded_at is null
       and (start_time, end_time, staff_id) is distinct from (new.start_time, new.end_time, new.staff_id);
  end if;
  -- other rooms or crew: a use was for what was booked then, so it no longer counts for the new ones (the holders that
  -- already overlapped keep their mark while the time is unchanged, zella_reservation_sync)
  if tg_op = 'UPDATE' and (new.resource_ids, new.crew_staff_ids) is distinct from (old.resource_ids, old.crew_staff_ids) then
    update public.book_anyway_uses set superseded_at = now()
     where business_id = new.business_id and appointment_id = new.id and superseded_at is null;
  end if;
  if position(new.id::text || ',' in coalesce(current_setting('zella.book_anyway_ids', true), '')) = 0 then return null; end if;
  perform set_config('zella.book_anyway_ids', replace(current_setting('zella.book_anyway_ids', true), new.id::text || ',', ''), true);
  -- only an override the conflict guard accepted: the booking holds time in the future, the guard consumed the flag
  -- (it removes it when it accepts, for a person who can edit this business, and appends a note, which can already be
  -- at its 500 character cap) and the person can edit this business; a cancelled booking records nothing
  if not public.zella_appointment_holds_time(new.status, new.booking_state, new.hold_expires_at) or new.end_time <= now()
     or coalesce(new.metadata ? 'allow_overlap', false) or not public.zella_can_edit(new.business_id) then
    return null;
  end if;
  if auth.uid() is null or new.conflict_note is null then return null; end if;
  insert into public.book_anyway_uses (business_id, appointment_id, staff_id, start_time, end_time, used_by)
  values (new.business_id, new.id, new.staff_id, new.start_time, new.end_time, auth.uid());
  perform public.zella_actor_audit(auth.uid(), 'booking.book_anyway_used', 'appointment', new.id, new.business_id, null,
    jsonb_build_object('start_time', new.start_time, 'end_time', new.end_time, 'staff_id', new.staff_id));
  return null;
end $$;
revoke all on function public.zella_book_anyway_record() from public, anon, authenticated;
drop trigger if exists zella_book_anyway_record on public.appointments;
create trigger zella_book_anyway_record after insert or update on public.appointments for each row execute function public.zella_book_anyway_record();

-- 4. the reservation may overlap only when a recorded use matches the booking as it is now
do $$
declare d text := pg_get_functiondef('public.zella_reservation_sync()'::regprocedure);
  v_old constant text := '  v_overlap := new.conflict_note is not null;';
  v_new constant text := '  v_overlap := exists (select 1 from public.book_anyway_uses u where u.business_id = new.business_id and u.appointment_id = new.id
                        and u.start_time = new.start_time and u.end_time = new.end_time and u.staff_id is not distinct from new.staff_id
                        and u.superseded_at is null);   /* AA17 */';
begin
  if position(v_new in d) > 0 then return; end if;
  if (length(d) - length(replace(d, v_old, ''))) / length(v_old) <> 1 then raise exception 'VERSION_MISMATCH: zella_reservation_sync block not found once'; end if;
  execute replace(d, v_old, v_new);
end $$;

-- overlaps that existed before: recorded once, so nothing changes for them
insert into public.book_anyway_uses (business_id, appointment_id, staff_id, start_time, end_time, kind)
select distinct a.business_id, a.id, a.staff_id, a.start_time, a.end_time, 'existing'
  from public.resource_reservations r join public.appointments a on a.id = r.appointment_id
 where r.overlap_allowed and r.active
   and not exists (select 1 from public.book_anyway_uses u where u.appointment_id = a.id);

create or replace function public.zella_book_anyway_set(p_business uuid, p_on boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; v_was boolean;
begin
  -- AA17: the business owner only. The member row is locked: a suspension in flight finishes first and is then seen
  -- (the row no longer matches), and one that comes after waits for this change
  if auth.uid() is null or not exists (select 1 from public.business_members m where m.business_id = p_business and m.user_id = auth.uid()
                                         and m.status = 'active' and m.role = 'owner' for share) then
    raise exception 'NOT_ALLOWED';
  end if;
  if p_on is null then raise exception 'DECISION_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  perform 1 from public.businesses where id = p_business for update;
  v_was := exists (select 1 from public.business_book_anyway where business_id = p_business);
  if p_on = v_was then return jsonb_build_object('business_id', p_business, 'book_anyway', p_on, 'changed', false); end if;
  if p_on then
    insert into public.business_book_anyway (business_id, reason, enabled_by) values (p_business, v_reason, auth.uid());
  else
    delete from public.business_book_anyway where business_id = p_business;
  end if;
  perform public.zella_actor_audit(auth.uid(), case when p_on then 'booking.book_anyway_on' else 'booking.book_anyway_off' end, 'business', p_business, p_business,
    jsonb_build_object('book_anyway', v_was), jsonb_build_object('book_anyway', p_on, 'reason', v_reason));
  return jsonb_build_object('business_id', p_business, 'book_anyway', p_on, 'changed', true);
end $$;
revoke all on function public.zella_book_anyway_set(uuid, boolean, text) from public, anon;
grant execute on function public.zella_book_anyway_set(uuid, boolean, text) to authenticated;

create or replace function public.zella_book_anyway_uses(p_business uuid, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_location_actor(p_business, array['owner', 'admin'], null, null);   -- the business's owners and admins only
  if p_limit is null or p_limit < 1 or p_limit > 200 then raise exception 'BAD_INPUT'; end if;
  return jsonb_build_object('business_id', p_business,
    'book_anyway', exists (select 1 from public.business_book_anyway where business_id = p_business),
    'items', coalesce((select jsonb_agg(jsonb_build_object('appointment_id', u.appointment_id, 'used_by', u.used_by, 'used_at', u.used_at,
                         'start_time', u.start_time, 'end_time', u.end_time, 'kind', u.kind) order by u.used_at desc)
                         from (select * from public.book_anyway_uses where business_id = p_business order by used_at desc limit p_limit) u), '[]'));
end $$;
revoke all on function public.zella_book_anyway_uses(uuid, integer) from public, anon;
grant execute on function public.zella_book_anyway_uses(uuid, integer) to authenticated;

commit;
