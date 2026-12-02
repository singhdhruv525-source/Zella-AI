-- Zella Voice: opening hours that run past midnight, and booking slots that cross midnight (date and time zone review
-- of 2 Dec 2026, finding F6; BIZ-4, DB-9, DB-10). Before this file the check closes > opens refused a bar's 18:00 to
-- 02:00, and the slot search refused every slot whose end fell on the next local day, so a 24/7 locksmith never
-- offered 23:30 to 00:30.
--
--   business_hours: the check closes > opens becomes closes <> opens (business_hours_not_empty). A closing time
--     earlier than the opening time means the next morning; 23:59 means midnight (the 24/7 rows "00:00 to 23:59").
--   zella_open_ranges(business, from_day, to_day)   the business's open wall-clock time for the hours that START on
--     those local days, as one tsmultirange: weekly rows, overnight rows into the next day, a closure day's special
--     hours instead of its own rows (closed all day: none). A closure closes that day's own opening; the night before
--     still runs past midnight into it. Adjacent ranges join, so 24/7 is one range.
-- Replaced (each must be exactly the version of production plus sql/zella_business_clock.sql and sql/zella_ai_dates.sql,
-- or this file's; else VERSION_MISMATCH and nothing changes, DB-3):
--   zella_available_slots      with business hours: a slot is offered when the open ranges hold it whole, across
--                              midnight too; staff working hours and the 09:00 to 17:00 default are unchanged
--   zella_business_open        open, closed or holiday from the open ranges (the night before included); next_open is
--                              the start of the next range
--   zella_save_business_hours  takes overnight rows; same opening and closing time stays CLOSES_BEFORE_OPENS; overlaps
--                              are found across midnight and across Saturday into Sunday (HOURS_OVERLAP)
-- Daylight saving: slots stay on the UTC grid, so a wall time that doesn't exist (02:30 on 14 Mar 2027) is never
-- offered, and a picked one is read forward (03:30 EDT); the repeated 01:30 on 7 Nov 2027 is the second one (standard
-- time), as Postgres reads it and web/src/businessTime.js now does too.
-- Who: no grant changes; zella_open_ranges is server only (SEC-7). Needs sql/zella_ai_dates.sql. Safe to run twice.
-- Verify: insert a 18:00-02:00 row for a test business on an isolated copy; zella_available_slots offers 23:30.
-- Needs the owner's approval before it is applied to production (NN-4). Merge note: the locations branch refuses
-- closes <= opens for a location's hours (zella_locations.sql); it adopts zella_open_ranges at the merge.
-- Rollback: sql/rollback/zella_overnight_hours_rollback.sql (refuses while an overnight row is stored). Tests:
-- tests/datetime/run.sh.
begin;

do $$
declare s text;
  replaced constant jsonb := '{
    "public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)": [
        "5848fbf4024b7da8a49950aab849dcee",
        "e2765f525483d80b9dafdab0ce605e56"
    ],
    "public.zella_business_open(uuid,timestamp with time zone)": [
        "315f4d58428610d47172b1492feb9954",
        "2826c2b72ed7b81c4dadd8356ac3703b"
    ],
    "public.zella_save_business_hours(uuid,jsonb)": [
        "b97c330a3ab6985e5b0107ead23eca3b",
        "0c59af67fe0319ded71d677705663c9d"
    ]
}';
  added constant jsonb := '{
    "public.zella_open_ranges(uuid,date,date)": "223d1282203cd11d59ebb41e51b52e9c"
}';
begin
  if to_regprocedure('public.zella_offset_instant(text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_ai_dates.sql first';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    if not (md5(pg_get_functiondef(to_regprocedure(s))) in (replaced -> s ->> 0, replaced -> s ->> 1)) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

alter table public.business_hours drop constraint if exists business_hours_check;
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_hours'::regclass and conname = 'business_hours_not_empty') then
    alter table public.business_hours add constraint business_hours_not_empty check (closes <> opens);
  end if;
end $$;

-- ---- the business's open wall-clock time for the hours that start on these local days (F6)
create or replace function public.zella_open_ranges(p_business uuid, p_from date, p_to date) returns tsmultirange
language sql stable security definer set search_path = public as $$
  with days as (select g::date d from generate_series(p_from, least(p_to, p_from + 400), interval '1 day') g),
  closed as (
    select d.d, c.opens, c.closes
      from days d
      cross join lateral (select c.opens, c.closes from public.business_closures c
                           where c.business_id = p_business and d.d between c.starts_on and c.ends_on
                           order by (c.opens is null) desc limit 1) c),
  rows as (
    select d.d, h.opens o, h.closes cl
      from days d join public.business_hours h on h.business_id = p_business and h.weekday = extract(dow from d.d)::smallint
     where not exists (select 1 from closed x where x.d = d.d)
    union all
    select d, opens, closes from closed where opens is not null and closes is not null and opens <> closes)
  select coalesce(range_agg(tsrange(r.d + r.o,
           case when r.cl >= time '23:59' then (r.d + 1)::timestamp     -- 23:59 is midnight (the 24/7 rows)
                when r.cl <= r.o then (r.d + 1) + r.cl                  -- past midnight: the next morning
                else r.d + r.cl end)), '{}'::tsmultirange)
    from rows r;
$$;

-- ---- replaced: public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)
CREATE OR REPLACE FUNCTION public.zella_available_slots(p_business_id uuid, p_from timestamp with time zone DEFAULT now(), p_to timestamp with time zone DEFAULT (now() + '7 days'::interval), p_duration_minutes integer DEFAULT 30, p_staff_id uuid DEFAULT NULL::uuid, p_step_minutes integer DEFAULT 30, p_limit integer DEFAULT 12, p_ignore_appointment uuid DEFAULT NULL::uuid)
 RETURNS TABLE(slot_start timestamp with time zone, slot_end timestamp with time zone, staff_id uuid, staff_name text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tz text;
  v_duration interval := make_interval(mins => greatest(5, coalesce(p_duration_minutes, 30)));
  v_step interval := make_interval(mins => greatest(5, coalesce(p_step_minutes, 30)));
  v_has_staff boolean;
  v_has_hours boolean;
  v_open tsmultirange;
  v_tables boolean := public.zella_table_mode(p_business_id);   /* zella_tables */
  v_buffer interval := make_interval(mins => public.zella_booking_buffer(p_business_id)); /* zella_booking_buffers */  -- hours: the business has opening hours of its own
begin
  if auth.uid() is not null and not exists (
    select 1 from public.business_members m
     where m.business_id = p_business_id and m.user_id = auth.uid() and m.status = 'active'
  ) then
    raise exception 'NOT_ALLOWED';
  end if;

  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = p_business_id;
  if v_tz is null then
    raise exception 'BUSINESS_NOT_FOUND';
  end if;
  select exists (select 1 from public.staff_members s where s.business_id = p_business_id and s.is_active) into v_has_staff;
  select exists (select 1 from public.business_hours h where h.business_id = p_business_id) into v_has_hours;  -- hours
  if v_has_hours then   -- the business's open time, past midnight too (F6)
    v_open := public.zella_open_ranges(p_business_id, (greatest(p_from, now()) at time zone v_tz)::date - 1, (p_to at time zone v_tz)::date + 1);
  end if;

  return query
  with people as (
    select s.id as sid, s.name as sname, s.working_hours as hours
      from public.staff_members s
     where s.business_id = p_business_id and s.is_active and (p_staff_id is null or s.id = p_staff_id)
    union all
    select null::uuid, null::text, '{}'::jsonb
     where not v_has_staff
  ),
  candidates as (
    select p.sid, p.sname, p.hours, g.t as t
      from people p,
           generate_series(
             date_trunc('hour', greatest(p_from, now())) + (ceil(extract(minute from greatest(p_from, now())) / (extract(epoch from v_step) / 60)) * v_step),  -- hours: whole-hour steps divided by 0
             p_to, v_step) as g(t)
  ),
  checked as (
    select c.*,
           (c.t at time zone v_tz) as lstart,
           ((c.t + v_duration) at time zone v_tz) as lend,
           to_char(c.t at time zone v_tz, 'dy') as dow
      from candidates c
  ),
  resolved as (
    select k.*,
           coalesce(k.hours -> lower(k.dow), '{}'::jsonb) as d
      from checked k
  )
  select r.t, r.t + v_duration, r.sid, r.sname
    from resolved r
   where ((r.hours = '{}'::jsonb and v_has_hours) or r.lstart::date = r.lend::date)   -- the business's own hours may cross midnight (F6)
     and (
       case
         when r.hours = '{}'::jsonb and v_has_hours then  -- hours: no hours of their own, so the business's (closures included)
           v_open @> tsrange(r.lstart, r.lend)
         when r.hours = '{}'::jsonb then
           r.dow not in ('sat', 'sun') and r.lstart::time >= time '09:00' and r.lend::time <= time '17:00'
         else
           coalesce((r.d ->> 'on')::boolean, false)
           and r.lstart::time >= coalesce(nullif(r.d ->> 'start', '')::time, time '09:00')
           and r.lend::time <= coalesce(nullif(r.d ->> 'end', '')::time, time '17:00')
           and not (
             nullif(r.d ->> 'break_start', '') is not null and nullif(r.d ->> 'break_end', '') is not null
             and r.lstart::time < (r.d ->> 'break_end')::time and r.lend::time > (r.d ->> 'break_start')::time
           )
       end
     )
     and ((r.hours = '{}'::jsonb and v_has_hours) or not exists (   /* zella_holiday_availability: closed days, and special hours on those days */
       select 1 from public.business_closures hc
        where hc.business_id = p_business_id and r.lstart::date between hc.starts_on and hc.ends_on
          and (hc.opens is null or hc.closes is null or r.lstart::time < hc.opens or r.lend::time > hc.closes)
     ))
     and not exists (
       select 1 from public.blocked_times bt
        where bt.business_id = p_business_id
          and ((bt.staff_id is null and bt.resource_id is null) or bt.staff_id = r.sid)   /* zella_slots_resource_blocks: a block on a resource doesn't close the business */
          and bt.start_time < r.t + v_duration and bt.end_time > r.t
     )
     and (v_tables or not exists (
       select 1 from public.appointments a
        where a.business_id = p_business_id
          and a.status not in ('cancelled', 'no_show', 'completed')
          and (p_ignore_appointment is null or a.id <> p_ignore_appointment)
          and coalesce(to_jsonb(a) ->> 'booking_state', 'confirmed') <> 'requested'
          and not (coalesce(to_jsonb(a) ->> 'booking_state', '') = 'tentative' and coalesce((to_jsonb(a) ->> 'hold_expires_at')::timestamptz, now() + interval '1 minute') < now())
          and (r.sid is null or a.staff_id = r.sid)
          and a.start_time < r.t + v_duration + v_buffer and a.end_time + v_buffer > r.t
     ))
   order by r.t, r.sname nulls last
   limit greatest(1, least(coalesce(p_limit, 12), 50));
end;
$function$;

-- ---- replaced: public.zella_business_open(uuid,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.zella_business_open(p_business_id uuid, p_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tz text; v_local timestamp; v_day date; v_clo record; v_open tsmultirange; v_next timestamp;
begin
  select coalesce(timezone, 'America/New_York') into v_tz from public.businesses where id = p_business_id;
  if v_tz is null then return jsonb_build_object('open', true, 'reason', 'no_hours_set'); end if;
  v_local := p_at at time zone v_tz; v_day := v_local::date;
  -- the open wall-clock time from yesterday's hours (they may run past midnight) to 60 days ahead (F6)
  v_open := public.zella_open_ranges(p_business_id, v_day - 1, v_day + 60);
  select min(lower(r)) into v_next from unnest(v_open) r where lower(r) > v_local;

  select * into v_clo from public.business_closures c
   where c.business_id = p_business_id and v_day between c.starts_on and c.ends_on order by (c.opens is null) desc limit 1;
  if found then
    if v_open @> v_local then return jsonb_build_object('open', true, 'reason', 'open', 'label', v_clo.label); end if;
    return jsonb_build_object('open', false, 'reason', 'holiday', 'label', v_clo.label, 'next_open', v_next at time zone v_tz);
  end if;

  if not exists (select 1 from public.business_hours h where h.business_id = p_business_id) then
    return jsonb_build_object('open', true, 'reason', 'no_hours_set');
  end if;
  if v_open @> v_local then
    return jsonb_build_object('open', true, 'reason', 'open');
  end if;
  return jsonb_build_object('open', false, 'reason', 'closed_hours', 'next_open', v_next at time zone v_tz);
end $function$;

-- ---- replaced: public.zella_save_business_hours(uuid,jsonb)
CREATE OR REPLACE FUNCTION public.zella_save_business_hours(p_business_id uuid, p_hours jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb; n integer := 0; v_day int; v_open time; v_close time;
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) or auth.uid() is null then raise exception 'NOT_ALLOWED'; end if;
  if jsonb_typeof(p_hours) is distinct from 'array' or jsonb_array_length(p_hours) > 42 then raise exception 'BAD_INPUT'; end if;
  -- Check everything before changing anything.
  for r in select * from jsonb_array_elements(p_hours) loop
    begin
      v_day := (r ->> 'weekday')::int; v_open := (r ->> 'opens')::time; v_close := (r ->> 'closes')::time;
    exception when others then raise exception 'BAD_HOURS';
    end;
    if v_day is null or v_day not between 0 and 6 or v_open is null or v_close is null then raise exception 'BAD_HOURS'; end if;
    if v_close = v_open then raise exception 'CLOSES_BEFORE_OPENS'; end if;   -- earlier than opening: the next morning (F6)
  end loop;
  -- overlaps on a reference week (Sunday 3 Jan 2027), past midnight and from Saturday into Sunday too
  if exists (with x as (select a.i, date '2027-01-03' + (a.v ->> 'weekday')::int d, (a.v ->> 'opens')::time o, (a.v ->> 'closes')::time c
                          from jsonb_array_elements(p_hours) with ordinality a(v, i)),
                  r as (select i, tsrange(d + o, case when c >= time '23:59' then (d + 1)::timestamp when c <= o then (d + 1) + c else d + c end) w from x),
                  wk as (select i, w from r union all select i, tsrange(lower(w) + interval '7 days', upper(w) + interval '7 days') from r)
             select 1 from r a join wk b on a.i <> b.i and a.w && b.w) then
    raise exception 'HOURS_OVERLAP';
  end if;

  perform 1 from public.businesses where id = p_business_id for update;   -- one save at a time per business
  delete from public.business_hours where business_id = p_business_id;
  insert into public.business_hours (business_id, weekday, opens, closes)
  select p_business_id, (e ->> 'weekday')::smallint, (e ->> 'opens')::time, (e ->> 'closes')::time from jsonb_array_elements(p_hours) e;
  get diagnostics n = row_count;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'business.hours_updated', 'business', p_business_id, jsonb_build_object('hours', p_hours));
  return n;
end $function$;

revoke all on function public.zella_open_ranges(uuid, date, date) from public, anon, authenticated;

commit;
