-- Zella Voice: locations, the reads the approved Locations screens need (open now, waiting, staff, calls today,
-- history) and the staff to location link (REQ-LOC-02, LO7, AA21, UX-1).
-- Purpose:
--   1. staff_locations (tenant owned, TEN-5 composite keys): a bookable staff member linked to chosen locations. No rows =
--      works at every location, as for members (LO11), so nobody's bookings change. zella_staff_locations_set(staff,
--      locations[], reason): the business's owner or admin, or a platform admin with businesses.manage and a reason.
--      Staff weren't linked to locations before; this is the smallest link the staff card needs.
--   2. zella_location_open_at(location, at) (server helper) and, in the card, "open now": open or closed from the
--      location's own hours, the business's closed days plus the location's own, in the location's time zone (or the
--      business's), on the location's clock (AA21). Today's hours and the next opening time. Paused or closed locations
--      are closed now. No hours at all reads "no_hours_set" (as zella_business_open does).
--   3. Waiting: callbacks due, calls needing a person, and how many of those are overdue (30 minutes, section 28), read by
--      location_id. Rows with no location_id count for the main location until the approved batch fill runs, and the
--      result says how many (unassigned_counted_as_main) so the screen can say so.
--   4. Staff: active staff here, bookable (with working hours), and who works only here (staff linked only here and
--      members limited only here). Counts only, no names (PRV-7).
--   5. Calls today in the location's time zone, and the same weekday last week up to the same time of day.
--   6. zella_location_card(location) returns 2 to 5 for one location; zella_location_cards(business, limit, offset) for the
--      list, paginated (SCL-1). zella_location_history(location, limit, before) reads the location's audit rows: who,
--      when, what, reason, newest first, paginated.
-- Who: business members who can see the location (owner, admin, manager; staff and viewers get open now only), and
-- platform admins with businesses.view and a two step sign in. History: owners and admins, and platform admins.
-- Dependencies: sql/zella_locations.sql, sql/zella_location_lifecycle.sql. Version guard (DB-3): every function here
-- must be absent or exactly this file's. Safe to run twice. Verify: tests/location_screens/run.sh.
-- Rollback: sql/rollback/zella_location_screens_rollback.sql. Needs the owner's approval before production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- staff_members carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_staff_locations_set(uuid,uuid[],text,uuid[])": "620b8d3d26bbad89e83dcfcabc3eee4a",
    "public.zella_location_period_next(date,time,time,text,timestamptz)": "0b3bcbca77679b3c66307d23f1f99c74",
    "public.zella_location_local_first(timestamp,text,timestamptz)": "b56a5cb83290ac5b9001c29244cd6134",
    "public.zella_location_open_at(uuid,timestamptz)": "10ae1448a7d77d4d06b68a6228a2ddb1",
    "public.zella_location_waiting(uuid)": "c467159da68456b6a95c05ed2d6a8f46",
    "public.zella_location_staff(uuid)": "9f5c07966c35f0c94559de67190f0d37",
    "public.zella_location_calls_today(uuid)": "fc4e32bab7f053aa8e5384e83081cbf5",
    "public.zella_location_card(uuid)": "87339657e594c9a330c1f10b7cf182c0",
    "public.zella_location_cards(uuid,integer,integer)": "5c75d3e845d585c6063fba3551db1afb",
    "public.zella_location_history(uuid,integer,timestamptz,uuid)": "f96704ac8a0364218001aad49b5ef736"
  }';
begin
  if to_regprocedure('public.zella_location_effective(uuid,text)') is null or to_regprocedure('public.zella_location_allowance(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_locations.sql and sql/zella_location_lifecycle.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create table if not exists public.staff_locations (
  business_id uuid not null,
  staff_id uuid not null,
  location_id uuid not null,
  created_by uuid,
  created_at timestamptz not null default now(),
  primary key (staff_id, location_id),
  constraint staff_locations_staff_fkey foreign key (business_id, staff_id) references public.staff_members (business_id, id) on delete cascade,
  constraint staff_locations_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id) on delete cascade
);
comment on table public.staff_locations is 'Zella Voice bookable staff linked to chosen locations; no rows means every location (sql/zella_location_screens.sql)';
create index if not exists staff_locations_location_idx on public.staff_locations (business_id, location_id);
alter table public.staff_locations enable row level security;
revoke all on table public.staff_locations from public, anon, authenticated;
grant select on table public.staff_locations to authenticated;
drop policy if exists staff_locations_member_read on public.staff_locations;
create policy staff_locations_member_read on public.staff_locations for select to authenticated using (public.is_business_member(business_id));

-- p_expected: the links the person saw (empty: all); if the saved ones differ now, STALE and nothing changes (owner
-- decision, 4 Dec 2026). Null: not checked (older callers)
create or replace function public.zella_staff_locations_set(p_staff uuid, p_locations uuid[], p_reason text default null, p_expected uuid[] default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.staff_members; a jsonb; v_old uuid[]; v_new uuid[];
begin
  select * into s from public.staff_members where id = p_staff;
  if s.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(s.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  -- a missing location is refused, never read as "every location" (SEC-9); an empty list (or null) still means all
  if exists (select 1 from unnest(coalesce(p_locations, '{}')) x where x is null) then raise exception 'BAD_INPUT'; end if;
  v_new := (select array_agg(distinct x order by x) from unnest(coalesce(p_locations, '{}')) x);
  -- the lock a close takes (zella_location_close): a close in flight finishes first and its location is then refused; a
  -- close that comes after this waits for it and sees the new links (STAFF_ONLY_HERE)
  perform 1 from public.businesses where id = s.business_id for update;
  if exists (select 1 from unnest(coalesce(v_new, '{}')) x where not exists (select 1 from public.locations l where l.id = x and l.business_id = s.business_id and l.status <> 'closed')) then
    raise exception 'LOCATION_NOT_IN_BUSINESS';
  end if;
  perform 1 from public.staff_members where id = s.id for update;
  v_old := (select array_agg(location_id order by location_id) from public.staff_locations where staff_id = s.id);
  if v_old is not distinct from v_new then return jsonb_build_object('staff_id', s.id, 'locations', coalesce(to_jsonb(v_new), '"all"'), 'changed', false); end if;
  if p_expected is not null and v_old is distinct from (select array_agg(distinct x order by x) from unnest(p_expected) x where x is not null) then
    raise exception 'STALE' using hint = 'Where this staff member works changed since you opened it. Reload and try again.';
  end if;
  delete from public.staff_locations where staff_id = s.id;
  insert into public.staff_locations (business_id, staff_id, location_id, created_by) select s.business_id, s.id, x, auth.uid() from unnest(coalesce(v_new, '{}')) x;
  perform public.zella_actor_audit(auth.uid(), 'location.staff_links_changed', 'staff_member', s.id, s.business_id,
    jsonb_build_object('locations', coalesce(to_jsonb(v_old), '"all"')), jsonb_build_object('locations', coalesce(to_jsonb(v_new), '"all"'), 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('staff_id', s.id, 'locations', coalesce(to_jsonb(v_new), '"all"'), 'changed', true);
end $$;
revoke all on function public.zella_staff_locations_set(uuid, uuid[], text, uuid[]) from public, anon;
grant execute on function public.zella_staff_locations_set(uuid, uuid[], text, uuid[]) to authenticated;

-- the first moment after p_after that a local wall time happens in p_tz (server helper). A time the clock repeats when
-- it falls back has two moments, whatever the size of the change (an hour, or 30 minutes on Lord Howe Island): both
-- are worked out from the real offsets around it and the earlier one after p_after wins. A time the clock skips when it
-- springs forward has none: the moment of the jump is used (the first moment whose local time is at or past it; 02:30
-- on a night that goes from 02:00 to 03:00 is 03:00, never 03:30).
create or replace function public.zella_location_local_first(p_local timestamp, p_tz text, p_after timestamptz)
returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare c timestamptz := p_local at time zone p_tz; o1 interval; o2 interval; r timestamptz; v_any boolean; lo bigint; hi bigint; mid bigint;
begin
  o1 := ((c - interval '3 hours') at time zone p_tz) - ((c - interval '3 hours') at time zone 'UTC');
  o2 := ((c + interval '3 hours') at time zone p_tz) - ((c + interval '3 hours') at time zone 'UTC');
  select min(x) filter (where p_after is null or x > p_after), count(*) > 0 into r, v_any
    from (select distinct x from (values (c), ((p_local - o1) at time zone 'UTC'), ((p_local - o2) at time zone 'UTC')) v(x)) d
   where (x at time zone p_tz) = p_local;
  if not v_any then
    -- in the gap: the jump lies between the wall time read at the offset after it and at the offset before it; the
    -- first second whose local time reaches p_local (one change in this 6 hour window, so the search is sound)
    lo := extract(epoch from (p_local - o2) at time zone 'UTC')::bigint; hi := extract(epoch from (p_local - o1) at time zone 'UTC')::bigint;
    if lo > hi then mid := lo; lo := hi; hi := mid; end if;
    while hi - lo > 1 loop
      mid := (lo + hi) / 2;
      if (to_timestamp(mid) at time zone p_tz) >= p_local then hi := mid; else lo := mid; end if;
    end loop;
    c := to_timestamp(hi);
    if p_after is null or c > p_after then r := c; end if;
  end if;
  return r;
end $$;
revoke all on function public.zella_location_local_first(timestamp, text, timestamptz) from public, anon, authenticated;

-- the first moment after p_after that a period of a local day (opens to closes) is open (server helper): its opening
-- time's first moment (zella_location_local_first), or, on a fall-back night, the moment the clock falls back into
-- the period (hours of 00:30 to 01:30: closed at 01:45 EDT, open again at 01:00 EST)
create or replace function public.zella_location_period_next(p_day date, p_opens time, p_closes time, p_tz text, p_after timestamptz)
returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare r timestamptz := public.zella_location_local_first(p_day + p_opens, p_tz, p_after); s timestamptz; e timestamptz;
        lo bigint; hi bigint; mid bigint; v_off interval; v_fb timestamptz; v_t time;
begin
  -- an opening the clock skips moves to the jump; it counts only if the period is still open then (02:30 to 04:00 opens
  -- at 03:00; 02:30 to 02:45 never opens that night)
  if r is not null and not ((r at time zone p_tz)::date = p_day and (r at time zone p_tz)::time >= p_opens and (r at time zone p_tz)::time < p_closes) then
    r := null;
  end if;
  s := p_day::timestamp at time zone p_tz; e := (p_day + 1)::timestamp at time zone p_tz;
  v_off := (e at time zone p_tz) - (e at time zone 'UTC');
  -- a fall back that day: the offset at the day's end is smaller than at its start; find its moment to the second
  if ((s at time zone p_tz) - (s at time zone 'UTC')) > v_off then
    lo := extract(epoch from s)::bigint; hi := extract(epoch from e)::bigint;
    while hi - lo > 1 loop
      mid := (lo + hi) / 2;
      if ((to_timestamp(mid) at time zone p_tz) - (to_timestamp(mid) at time zone 'UTC')) = v_off then hi := mid; else lo := mid; end if;
    end loop;
    v_fb := to_timestamp(hi); v_t := (v_fb at time zone p_tz)::time;
    if v_fb > p_after and v_t >= p_opens and v_t < p_closes and (r is null or v_fb < r) then r := v_fb; end if;
  end if;
  return r;
end $$;
revoke all on function public.zella_location_period_next(date, time, time, text, timestamptz) from public, anon, authenticated;

-- open or closed at a moment, on the location's clock (server helper; callers authorize first)
create or replace function public.zella_location_open_at(p_location uuid, p_at timestamptz default now())
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; v_tz text; v_local timestamp; v_day date; v_t time; v_hours jsonb; v_extra jsonb; v_lbl text; v_co time; v_cc time; v_closed_day boolean;
        v_today jsonb; v_next timestamptz; d integer; v_label text; v_end time; v_more time;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then return null; end if;
  v_tz := coalesce(public.zella_location_effective(l.id, 'time_zone') #>> '{}', 'America/New_York');
  begin v_local := p_at at time zone v_tz; exception when others then v_tz := 'America/New_York'; v_local := p_at at time zone v_tz; end;
  v_day := v_local::date; v_t := v_local::time;
  v_hours := coalesce(public.zella_location_effective(l.id, 'hours'), '[]');
  v_extra := coalesce((select s.value from public.location_settings s where s.location_id = l.id and s.setting_key = 'closures'), '[]');
  select coalesce(jsonb_agg(jsonb_build_object('opens', h ->> 'opens', 'closes', h ->> 'closes') order by h ->> 'opens'), '[]') into v_today
    from jsonb_array_elements(v_hours) h where (h ->> 'weekday')::int = extract(dow from v_local)::int;
  if l.status in ('paused', 'closed') then
    return jsonb_build_object('open', false, 'reason', l.status, 'time_zone', v_tz, 'local_time', to_char(v_local, 'YYYY-MM-DD"T"HH24:MI'), 'today_hours', v_today,
                              'paused_until', l.paused_until, 'next_open', case when l.status = 'paused' then l.paused_until end);
  end if;
  -- a closed day: this location's own (whole day, so it wins over a business short day) or the business's (all
  -- locations, may be partial)
  select e ->> 'label' into v_lbl from jsonb_array_elements(v_extra) e where v_day between (e ->> 'starts_on')::date and (e ->> 'ends_on')::date limit 1;
  v_closed_day := found;
  if not v_closed_day then
    select c.label, c.opens, c.closes into v_lbl, v_co, v_cc from public.business_closures c
     where c.business_id = l.business_id and v_day between c.starts_on and c.ends_on order by (c.opens is null) desc limit 1;
    v_closed_day := found;
  end if;
  if v_closed_day then
    if v_co is not null and v_t >= v_co and v_t < v_cc then
      return jsonb_build_object('open', true, 'reason', 'open', 'label', v_lbl, 'time_zone', v_tz, 'local_time', to_char(v_local, 'YYYY-MM-DD"T"HH24:MI'),
                                'today_hours', jsonb_build_array(jsonb_build_object('opens', to_char(v_co, 'HH24:MI'), 'closes', to_char(v_cc, 'HH24:MI'))),
                                'closes_at', public.zella_location_local_first(v_day + v_cc, v_tz, p_at));   -- the first after now (a repeated or skipped time)
    end if;
    v_label := coalesce(v_lbl, 'Closed');
    v_today := case when v_co is not null then jsonb_build_array(jsonb_build_object('opens', to_char(v_co, 'HH24:MI'), 'closes', to_char(v_cc, 'HH24:MI'))) else '[]' end;
    if v_co is not null then v_next := public.zella_location_period_next(v_day, v_co, v_cc, v_tz, p_at); end if;
  elsif jsonb_array_length(v_hours) = 0 then
    return jsonb_build_object('open', true, 'reason', 'no_hours_set', 'time_zone', v_tz, 'local_time', to_char(v_local, 'YYYY-MM-DD"T"HH24:MI'), 'today_hours', '[]'::jsonb);
  elsif exists (select 1 from jsonb_array_elements(v_today) h where v_t >= (h ->> 'opens')::time and v_t < (h ->> 'closes')::time) then
    -- the end of the continuous opening: a period that starts at or before the current end and runs past it (09:00 to
    -- 12:00 then 12:00 to 17:00 closes at 17:00); the end only moves later, so this stops
    select max((h ->> 'closes')::time) into v_end from jsonb_array_elements(v_today) h where v_t >= (h ->> 'opens')::time and v_t < (h ->> 'closes')::time;
    loop
      select max((h ->> 'closes')::time) into v_more from jsonb_array_elements(v_today) h where (h ->> 'opens')::time <= v_end and (h ->> 'closes')::time > v_end;
      exit when v_more is null;
      v_end := v_more;
    end loop;
    return jsonb_build_object('open', true, 'reason', 'open', 'time_zone', v_tz, 'local_time', to_char(v_local, 'YYYY-MM-DD"T"HH24:MI'), 'today_hours', v_today,
      'closes_at', public.zella_location_local_first(v_day + v_end, v_tz, p_at));   -- the first after now (a repeated or skipped time)
  else
    -- every opening today, as its first moment after now (a repeated wall time can still be ahead, even past v_t)
    select min(public.zella_location_period_next(v_day, (h ->> 'opens')::time, (h ->> 'closes')::time, v_tz, p_at)) into v_next from jsonb_array_elements(v_today) h;
  end if;
  if v_next is null then
    for d in 1..60 loop
      continue when exists (select 1 from public.business_closures c where c.business_id = l.business_id and (v_day + d) between c.starts_on and c.ends_on and c.opens is null)
                 or exists (select 1 from jsonb_array_elements(v_extra) e where (v_day + d) between (e ->> 'starts_on')::date and (e ->> 'ends_on')::date);
      -- a business short day opens at its own time, not the usual hours; each period's first open moment (a repeated
      -- time, or the clock falling back into it), zella_location_period_next
      if exists (select 1 from public.business_closures c where c.business_id = l.business_id and (v_day + d) between c.starts_on and c.ends_on and c.opens is not null) then
        select min(public.zella_location_period_next(v_day + d, c.opens, c.closes, v_tz, p_at)) into v_next from public.business_closures c
         where c.business_id = l.business_id and (v_day + d) between c.starts_on and c.ends_on and c.opens is not null;
      elsif jsonb_array_length(v_hours) = 0 then
        v_next := public.zella_location_local_first((v_day + d) + time '00:00', v_tz, p_at);   -- no hours set: open all day, from local midnight
      else
        select min(public.zella_location_period_next(v_day + d, (h ->> 'opens')::time, (h ->> 'closes')::time, v_tz, p_at)) into v_next
          from jsonb_array_elements(v_hours) h where (h ->> 'weekday')::int = extract(dow from (v_day + d))::int;
      end if;
      exit when v_next is not null;
    end loop;
  end if;
  return jsonb_build_object('open', false, 'reason', case when v_label is not null then 'closed_day' else 'closed_hours' end, 'label', v_label,
                            'time_zone', v_tz, 'local_time', to_char(v_local, 'YYYY-MM-DD"T"HH24:MI'), 'today_hours', v_today, 'next_open', v_next);
end $$;
revoke all on function public.zella_location_open_at(uuid, timestamptz) from public, anon, authenticated;

-- rows of this location, plus rows with no location for the main one (until the approved batch fill)
create or replace function public.zella_location_waiting(p_location uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; v_cb integer; v_cbo integer; v_calls integer; v_callso integer; v_un integer;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then return null; end if;
  select count(*), count(*) filter (where c.due_at < now() - interval '30 minutes') into v_cb, v_cbo from public.callbacks c
   where c.business_id = l.business_id and (c.location_id = l.id or (l.is_main and c.location_id is null))
     and c.status not in ('completed', 'cancelled') and c.due_at <= now();
  select count(*), count(*) filter (where coalesce(c.escalated_at, c.created_at) < now() - interval '30 minutes') into v_calls, v_callso from public.calls c
   where c.business_id = l.business_id and (c.location_id = l.id or (l.is_main and c.location_id is null))
     and c.needs_human and c.escalation_resolved_at is null;
  v_un := case when l.is_main then
            (select count(*) from public.callbacks c where c.business_id = l.business_id and c.location_id is null and c.status not in ('completed', 'cancelled') and c.due_at <= now())
          + (select count(*) from public.calls c where c.business_id = l.business_id and c.location_id is null and c.needs_human and c.escalation_resolved_at is null) else 0 end;
  return jsonb_build_object('callbacks_due', v_cb, 'calls_need_person', v_calls, 'overdue', v_cbo + v_callso, 'unassigned_counted_as_main', v_un,
                            'backfill_pending', v_un > 0);
end $$;
revoke all on function public.zella_location_waiting(uuid) from public, anon, authenticated;

create or replace function public.zella_location_staff(p_location uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then return null; end if;
  return (select jsonb_build_object(
      'staff', count(*),
      'bookable', count(*) filter (where s.working_hours <> '{}'::jsonb),
      'staff_only_here', count(*) filter (where exists (select 1 from public.staff_locations x where x.staff_id = s.id)
                                           and not exists (select 1 from public.staff_locations x where x.staff_id = s.id and x.location_id <> l.id)),
      'members_only_here', (select count(*) from public.business_members m where m.business_id = l.business_id and m.status = 'active'
                               and exists (select 1 from public.member_locations x where x.member_id = m.id and x.location_id = l.id)
                               and not exists (select 1 from public.member_locations x where x.member_id = m.id and x.location_id <> l.id)),
      'linked', exists (select 1 from public.staff_locations x where x.business_id = l.business_id))
    from public.staff_members s
   where s.business_id = l.business_id and s.is_active
     and (not exists (select 1 from public.staff_locations x where x.staff_id = s.id)
          or exists (select 1 from public.staff_locations x where x.staff_id = s.id and x.location_id = l.id)));
end $$;
revoke all on function public.zella_location_staff(uuid) from public, anon, authenticated;

create or replace function public.zella_location_calls_today(p_location uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; v_tz text; v_local timestamp; v_start timestamptz; v_week timestamptz; v_week_now timestamptz; v_now integer; v_then integer;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then return null; end if;
  v_tz := coalesce(public.zella_location_effective(l.id, 'time_zone') #>> '{}', 'America/New_York');
  v_local := now() at time zone v_tz;
  -- local midnights as timestamp (date AT TIME ZONE would read the date on the session's clock)
  v_start := v_local::date::timestamp at time zone v_tz;
  v_week := (v_local::date - 7)::timestamp at time zone v_tz;
  v_week_now := (v_local - interval '7 days') at time zone v_tz;
  select count(*) filter (where c.created_at >= v_start),
         count(*) filter (where c.created_at >= v_week and c.created_at < v_week_now)
    into v_now, v_then
    from public.calls c
   where c.business_id = l.business_id and (c.location_id = l.id or (l.is_main and c.location_id is null))
     and c.created_at >= v_week;
  return jsonb_build_object('today', v_now, 'same_day_last_week', v_then, 'time_zone', v_tz, 'compared_until', to_char(v_local, 'HH24:MI'));
end $$;
revoke all on function public.zella_location_calls_today(uuid) from public, anon, authenticated;

create or replace function public.zella_location_card(p_location uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; a jsonb; v_full boolean;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin', 'manager', 'staff', 'viewer'], 'businesses.view', null);
  if a ->> 'kind' = 'member' and not public.zella_location_visible(l.id) then raise exception 'NOT_ALLOWED'; end if;
  v_full := a ->> 'kind' = 'platform' or a ->> 'role' in ('owner', 'admin', 'manager');
  return jsonb_build_object('location_id', l.id, 'name', l.name, 'status', l.status, 'is_main', l.is_main,
    'open_now', public.zella_location_open_at(l.id, now()),
    'waiting', case when v_full then public.zella_location_waiting(l.id) end,
    'staff', case when v_full then public.zella_location_staff(l.id) end,
    'calls_today', case when v_full then public.zella_location_calls_today(l.id) end);
end $$;
revoke all on function public.zella_location_card(uuid) from public, anon;
grant execute on function public.zella_location_card(uuid) to authenticated;

create or replace function public.zella_location_cards(p_business uuid, p_limit integer default 24, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a jsonb;
begin
  a := public.zella_location_actor(p_business, array['owner', 'admin', 'manager', 'staff', 'viewer'], 'businesses.view', null);
  if p_limit is null or p_limit < 1 or p_limit > 50 or p_offset is null or p_offset < 0 then raise exception 'BAD_INPUT'; end if;
  return jsonb_build_object('business_id', p_business, 'limit', p_limit, 'offset', p_offset,
    'total', (select count(*) from public.locations l where l.business_id = p_business and l.status <> 'closed' and (a ->> 'kind' = 'platform' or public.zella_location_visible(l.id))),
    'items', coalesce((select jsonb_agg(public.zella_location_card(x.id) order by x.is_main desc, lower(x.name))
                         from (select l.id, l.is_main, l.name from public.locations l
                                where l.business_id = p_business and l.status <> 'closed' and (a ->> 'kind' = 'platform' or public.zella_location_visible(l.id))
                                order by l.is_main desc, lower(l.name) limit p_limit offset p_offset) x), '[]'));
end $$;
revoke all on function public.zella_location_cards(uuid, integer, integer) from public, anon;
grant execute on function public.zella_location_cards(uuid, integer, integer) to authenticated;

-- pages back with the cursor (next_before, next_before_id): rows at the same moment are never skipped
create or replace function public.zella_location_history(p_location uuid, p_limit integer default 25, p_before timestamptz default null,
                                                         p_before_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; v_items jsonb; v_last_at timestamptz; v_last_id uuid;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.view', null);
  if p_limit is null or p_limit < 1 or p_limit > 100 then raise exception 'BAD_INPUT'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('at', x.created_at, 'action', x.action, 'by_user', x.user_id,
           'by_name', nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
           'by', coalesce(x.new_data ->> 'by', case when x.user_id is null then 'system' end), 'reason', x.new_data ->> 'reason',
           'before', x.old_data, 'after', x.new_data - 'reason' - 'by') order by x.created_at desc, x.id), '[]'),
         (array_agg(x.created_at order by x.created_at desc, x.id))[p_limit], (array_agg(x.id order by x.created_at desc, x.id))[p_limit]
    into v_items, v_last_at, v_last_id
    from (select * from public.audit_logs g
           where g.business_id = l.business_id
             and (p_before is null or g.created_at < p_before or (p_before_id is not null and g.created_at = p_before and g.id > p_before_id))
             and (g.entity_id = l.id or g.new_data ->> 'location_id' = l.id::text)
           order by g.created_at desc, g.id limit p_limit) x
    left join public.profiles p on p.id = x.user_id;
  return jsonb_build_object('location_id', l.id, 'items', v_items, 'next_before', v_last_at, 'next_before_id', v_last_id);
end $$;
revoke all on function public.zella_location_history(uuid, integer, timestamptz, uuid) from public, anon;
grant execute on function public.zella_location_history(uuid, integer, timestamptz, uuid) to authenticated;

commit;
