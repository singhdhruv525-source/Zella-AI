-- Zella Voice: opening hours that run past midnight, and booking slots that cross midnight (date and time zone review
-- of 2 Dec 2026, finding F6; BIZ-4, DB-9, DB-10). Before this file the check closes > opens refused a bar's 18:00 to
-- 02:00, and the slot search refused every slot whose end fell on the next local day, so a 24/7 locksmith never
-- offered 23:30 to 00:30.
--
--   business_hours: the check closes > opens becomes closes <> opens (business_hours_not_empty). A closing time
--     earlier than the opening time means the next morning; 23:59 means midnight (the 24/7 rows "00:00 to 23:59").
--   zella_open_ranges(business, from_day, to_day)   (a signed-in caller must be a member or an active admin:
--     NOT_ALLOWED) the instants the business is open, for the hours that START on
--     those local days, as one tstzmultirange: weekly rows, overnight rows into the next day, a closure day's special
--     hours instead of its own rows (several on one day all apply: the latest opening to the earliest closing; any
--     closed-all-day closure wins, and closed all day is none). The days are counted as dates, whatever the session's zone. Owner decision, 3 Dec 2026: hours belong to the day
--     they start on, so a closure closes that day's own hours and the night before still runs past midnight into it
--     (Friday 18:00 to 02:00 is open at 01:30 on a closed Saturday). Adjacent ranges join, so 24/7 is one range. Every
--     day in the window is read.
--   zella_wall_instants(wall range, zone)   the instants whose wall-clock time in that zone falls in the range, split
--     at the zone's offset change: 00:00 to 03:00 on 7 Nov 2027 in New York is four hours (both 01:00s), and 22:00 to
--     01:15 that night is open until the first 01:15, closed, then open again from 01:00 to the second 01:15.
-- Replaced (each must be exactly the version of production plus sql/zella_business_clock.sql and sql/zella_ai_dates.sql,
-- or this file's; else VERSION_MISMATCH and nothing changes, DB-3):
--   zella_available_slots      with business hours: a slot is offered when the open ranges hold it whole, across
--                              midnight too; staff working hours and the 09:00 to 17:00 default are unchanged
--   zella_business_open        open, closed or holiday from the open ranges (the night before included); next_open is
--                              the start of the next range. A signed-in caller must be a member of the business or an
--                              active Zella Voice admin (NOT_ALLOWED; server calls have no session and pass)
--   zella_save_business_hours  takes overnight rows; same opening and closing time stays CLOSES_BEFORE_OPENS; overlaps
--                              are found across midnight and across Saturday into Sunday (HOURS_OVERLAP)
-- Daylight saving: slots stay on the UTC grid, so a wall time that doesn't exist (02:30 on 14 Mar 2027) is never
-- offered, and a picked one is read forward (03:30 EDT); the repeated 01:30 on 7 Nov 2027 is the second one (standard
-- time), as Postgres reads it and web/src/businessTime.js now does too. A slot is checked against the open instants in
-- elapsed time, so a slot across the repeated hour is offered exactly when every minute of it is inside the hours, and
-- next_open is the first open instant after the asked one, in UTC order. The offset change is found to the microsecond,
-- so hours that start or end at it (01:00 to 02:00 on 7 Nov 2027) join exactly there.
-- Every zone here comes through zella_subject_time_zone (owner decision, 4 Dec 2026): a stored zone Postgres doesn't
-- know (from before the zone check) falls back to the platform default instead of breaking a search or a call.
-- Who: no grant changes; zella_open_ranges and zella_wall_instants are server only (SEC-7). Needs sql/zella_ai_dates.sql. Safe to run twice.
-- Verify: insert a 18:00-02:00 row for a test business on an isolated copy; zella_available_slots offers 23:30.
-- Needs the owner's approval before it is applied to production (NN-4). Merge note: the locations branch refuses
-- closes <= opens for a location's hours (zella_locations.sql); it adopts zella_open_ranges at the merge.
-- Rollback: sql/rollback/zella_overnight_hours_rollback.sql (refuses while an overnight row is stored). Tests:
-- tests/datetime/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_hours carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)": [
        "5848fbf4024b7da8a49950aab849dcee",
        "54aa3481f964a58a50013767778bb2c7"
    ],
    "public.zella_business_open(uuid,timestamp with time zone)": [
        "315f4d58428610d47172b1492feb9954",
        "de75f600847bcbe2dff5f2574619f50e"
    ],
    "public.zella_save_business_hours(uuid,jsonb)": [
        "b97c330a3ab6985e5b0107ead23eca3b",
        "63f9a7910e57a68f24add0aff2546963"
    ]
}';
  added constant jsonb := '{
    "public.zella_wall_instants(tsrange,text)": "14d43f26b5fda7ec23aef8e7835f62c6",
    "public.zella_open_ranges(uuid,date,date)": "de1e8f3aa98839471809f4d793424d15"
}';
begin
  if to_regprocedure('public.zella_offset_instant(text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_ai_dates.sql first';
  end if;
  if to_regprocedure('public.zella_subject_time_zone(uuid,uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_contact_window.sql first';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced -> s ->> 0 then n_before := n_before + 1;
    elsif v = replaced -> s ->> 1 then n_after := n_after + 1;
    else raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state: not applied (every function the earlier one, no helper of this file there), or applied
  -- (every function this file's, every helper there). A helper that exists before this file is never adopted, so
  -- its rollback can't drop something it didn't make
  if n_after > 0 and n_before > 0 then
    raise exception 'VERSION_MISMATCH: some functions are this file''s and some are the earlier versions';
  end if;
  if 3 > 0 and n_before = 3 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 3 > 0 and n_after = 3 and n_added < 2 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;

-- the checks are this file's to change only in a whole state: first apply, the old business_hours_check (closes >
-- opens) and no business_hours_not_empty; a reapply, exactly this file's business_hours_not_empty and no old check.
-- Anything else (a business_hours_not_empty it didn't make) stops before any change, so the rollback never drops a
-- check this file didn't add
do $$
declare v_old text; v_new text;
begin
  select pg_get_constraintdef(oid) into v_old from pg_constraint where conrelid = 'public.business_hours'::regclass and conname = 'business_hours_check';
  select pg_get_constraintdef(oid) into v_new from pg_constraint where conrelid = 'public.business_hours'::regclass and conname = 'business_hours_not_empty';
  if v_new is null and v_old is distinct from 'CHECK ((closes > opens))' then
    raise exception 'VERSION_MISMATCH: business_hours_check is not the closes > opens check this file replaces';
  elsif v_new is not null and (v_old is not null or v_new <> 'CHECK (((closes <> opens) AND (opens < ''24:00:00''::time without time zone)))') then
    raise exception 'VERSION_MISMATCH: a business_hours_not_empty check this file did not make already exists';
  end if;
end $$;
alter table public.business_hours drop constraint if exists business_hours_check;
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_hours'::regclass and conname = 'business_hours_not_empty') then
    alter table public.business_hours add constraint business_hours_not_empty check (closes <> opens and opens < time '24:00');
  end if;
end $$;

-- ---- the instants whose wall-clock time in p_tz falls in p_wall (a range of at most a few days: one offset change)
create or replace function public.zella_wall_instants(p_wall tsrange, p_tz text) returns tstzmultirange
language plpgsql stable set search_path = public as $$
declare lo timestamptz; hi timestamptz; m timestamptz; o1 interval; o2 interval;
begin
  if p_wall is null or isempty(p_wall) then return '{}'::tstzmultirange; end if;
  lo := (lower(p_wall) at time zone p_tz) - interval '3 hours';
  hi := (upper(p_wall) at time zone p_tz) + interval '3 hours';
  o1 := (lo at time zone p_tz) - (lo at time zone 'UTC');
  o2 := (hi at time zone p_tz) - (hi at time zone 'UTC');
  if o1 = o2 then
    return tstzmultirange(tstzrange((lower(p_wall) - o1) at time zone 'UTC', (upper(p_wall) - o1) at time zone 'UTC'));
  end if;
  while hi - lo > interval '1 microsecond' loop   -- hi becomes exactly the first instant on the new offset
    m := lo + (hi - lo) / 2;
    if (m at time zone p_tz) - (m at time zone 'UTC') = o1 then lo := m; else hi := m; end if;
  end loop;
  return tstzmultirange(tstzrange((lower(p_wall) - o1) at time zone 'UTC', greatest((lower(p_wall) - o1) at time zone 'UTC', least((upper(p_wall) - o1) at time zone 'UTC', hi))))
       + tstzmultirange(tstzrange(greatest((lower(p_wall) - o2) at time zone 'UTC', hi), greatest((lower(p_wall) - o2) at time zone 'UTC', hi, (upper(p_wall) - o2) at time zone 'UTC')));
end $$;

-- ---- the instants the business is open, for the hours that start on these local days (F6)
-- Owner decision (3 Dec 2026): hours belong to the day they start on. A closure day's own hours are replaced by its
-- special hours (closed all day: none), and the night before still runs past midnight into it.
create or replace function public.zella_open_ranges(p_business uuid, p_from date, p_to date) returns tstzmultirange
language plpgsql stable security definer set search_path = public as $$
declare v tstzmultirange; v_tz text;
begin
  -- it reads one business's hours: a signed-in caller must be a member of it or an active Zella Voice admin (TEN-3,
  -- SEC-5); its callers check first too, and server calls (no session) pass
  if auth.uid() is not null and not public.zella_is_member(p_business) and public.zella_admin_role() is null then
    raise exception 'NOT_ALLOWED';
  end if;
  -- the business's zone through the one lookup: a stored zone Postgres doesn't know falls back (owner decision, 4 Dec 2026)
  v_tz := public.zella_subject_time_zone(p_business, null);
  -- whole days counted from p_from (date + integer), never a timestamptz series in the session's zone, which skips
  -- past a midnight that zone doesn't have and then misses the last day
  with days as (select p_from + i d from generate_series(0, p_to - p_from) i),
  -- a closure day: closed all day when any closure of it is, else the special hours of every closure of it together
  -- (the latest opening to the earliest closing; none left is closed)
  closed as (
    select d.d, bool_or(c.opens is null or c.closes is null) full_day, max(c.opens) opens, min(c.closes) closes
      from days d
      join public.business_closures c on c.business_id = p_business and d.d between c.starts_on and c.ends_on
     group by d.d),
  rows as (
    select d.d, h.opens o, h.closes cl
      from days d join public.business_hours h on h.business_id = p_business and h.weekday = extract(dow from d.d)::smallint
     where not exists (select 1 from closed x where x.d = d.d)
    union all
    select d, opens, closes from closed where not full_day and opens < closes)
  select coalesce(range_agg(i), '{}'::tstzmultirange) into v
    from rows r
   cross join lateral unnest(public.zella_wall_instants(tsrange(r.d + r.o,
           case when r.cl >= time '23:59' then (r.d + 1)::timestamp     -- 23:59 is midnight (the 24/7 rows)
                when r.cl <= r.o then (r.d + 1) + r.cl                  -- past midnight: the next morning
                else r.d + r.cl end),
         v_tz)) i;
  return v;
end $$;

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
  v_open tstzmultirange;
  v_tables boolean := public.zella_table_mode(p_business_id);   /* zella_tables */
  v_buffer interval := make_interval(mins => public.zella_booking_buffer(p_business_id)); /* zella_booking_buffers */  -- hours: the business has opening hours of its own
begin
  if auth.uid() is not null and not exists (
    select 1 from public.business_members m
     where m.business_id = p_business_id and m.user_id = auth.uid() and m.status = 'active'
  ) then
    raise exception 'NOT_ALLOWED';
  end if;

  select public.zella_subject_time_zone(b.id, null) into v_tz from public.businesses b where b.id = p_business_id;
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
           v_open @> tstzrange(r.t, r.t + v_duration)   -- in elapsed time, so the repeated hour counts once each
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
  v_tz text; v_local timestamp; v_day date; v_clo record; v_open tstzmultirange; v_next timestamptz;
begin
  -- server calls only today (execute is granted to service_role), but a signed-in caller must be a member of this
  -- business, or an active Zella Voice admin inside an audited admin function, before anything is read (TEN-3, SEC-5)
  if auth.uid() is not null and not public.zella_is_member(p_business_id) and public.zella_admin_role() is null then
    raise exception 'NOT_ALLOWED';
  end if;
  -- the one zone lookup (a stored zone Postgres doesn't know falls back); no business: no zone
  select public.zella_subject_time_zone(id, null) into v_tz from public.businesses where id = p_business_id;
  if v_tz is null then return jsonb_build_object('open', true, 'reason', 'no_hours_set'); end if;
  v_local := p_at at time zone v_tz; v_day := v_local::date;
  -- the open instants from yesterday's hours (they may run past midnight) to 60 days ahead (F6); the next opening is
  -- the first one after p_at in UTC order, so a night across the repeated hour reopens at the second 01:00
  v_open := public.zella_open_ranges(p_business_id, v_day - 1, v_day + 60);
  select min(lower(r)) into v_next from unnest(v_open) r where lower(r) > p_at;

  select * into v_clo from public.business_closures c
   where c.business_id = p_business_id and v_day between c.starts_on and c.ends_on order by (c.opens is null) desc limit 1;
  if found then
    if v_open @> p_at then return jsonb_build_object('open', true, 'reason', 'open', 'label', v_clo.label); end if;
    return jsonb_build_object('open', false, 'reason', 'holiday', 'label', v_clo.label, 'next_open', v_next);
  end if;

  if not exists (select 1 from public.business_hours h where h.business_id = p_business_id) then
    return jsonb_build_object('open', true, 'reason', 'no_hours_set');
  end if;
  if v_open @> p_at then
    return jsonb_build_object('open', true, 'reason', 'open');
  end if;
  return jsonb_build_object('open', false, 'reason', 'closed_hours', 'next_open', v_next);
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
    if v_close = v_open or v_open = time '24:00' then raise exception 'CLOSES_BEFORE_OPENS'; end if;   -- earlier than opening: the next morning (F6); opening at 24:00 leaves no time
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
revoke all on function public.zella_wall_instants(tsrange, text) from public, anon, authenticated;

commit;
