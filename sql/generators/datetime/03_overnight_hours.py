NAME = 'zella_overnight_hours'
HEADER = r"""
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
"""
NEEDS = [('public.zella_offset_instant(text)', 'sql/zella_ai_dates.sql'), ('public.zella_subject_time_zone(uuid,uuid)', 'sql/zella_contact_window.sql')]
# the trigger or table change locks a table the voice and call path uses: lock_timeout 2s (gen.py, lock_block)
LOCK_TIMEOUT_TABLES = ['business_hours']
ADDED_SIGS = ['public.zella_wall_instants(tsrange,text)', 'public.zella_open_ranges(uuid,date,date)']
ADDED = r"""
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
"""


def slots(t):
    # a stored zone Postgres doesn't know falls back (zella_subject_time_zone) instead of stopping the search; a
    # business that doesn't exist still gives no zone (BUSINESS_NOT_FOUND)
    old = "  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = p_business_id;\n"
    assert t.count(old) == 1; t = t.replace(old, "  select public.zella_subject_time_zone(b.id, null) into v_tz from public.businesses b where b.id = p_business_id;\n")
    old = "  select exists (select 1 from public.business_hours h where h.business_id = p_business_id) into v_has_hours;  -- hours\n"
    new = old + ("  if v_has_hours then   -- the business's open time, past midnight too (F6)\n"
                 "    v_open := public.zella_open_ranges(p_business_id, (greatest(p_from, now()) at time zone v_tz)::date - 1, (p_to at time zone v_tz)::date + 1);\n"
                 "  end if;\n")
    assert t.count(old) == 1; t = t.replace(old, new)
    old = "  v_has_hours boolean;\n"
    assert t.count(old) == 1; t = t.replace(old, old + "  v_open tstzmultirange;\n")
    old = """   where r.lstart::date = r.lend::date
     and (
       case
         when r.hours = '{}'::jsonb and v_has_hours then  -- hours: no hours of their own, so the business's
           exists (select 1 from public.business_hours h
                    where h.business_id = p_business_id and h.weekday = extract(dow from r.lstart)::smallint
                      and r.lstart::time >= h.opens and r.lend::time <= h.closes)"""
    new = """   where ((r.hours = '{}'::jsonb and v_has_hours) or r.lstart::date = r.lend::date)   -- the business's own hours may cross midnight (F6)
     and (
       case
         when r.hours = '{}'::jsonb and v_has_hours then  -- hours: no hours of their own, so the business's (closures included)
           v_open @> tstzrange(r.t, r.t + v_duration)   -- in elapsed time, so the repeated hour counts once each"""
    assert t.count(old) == 1; t = t.replace(old, new)
    old = """     and not exists (   /* zella_holiday_availability: closed days, and special hours on those days */"""
    new = """     and ((r.hours = '{}'::jsonb and v_has_hours) or not exists (   /* zella_holiday_availability: closed days, and special hours on those days */"""
    assert t.count(old) == 1; t = t.replace(old, new)
    old = """          and (hc.opens is null or hc.closes is null or r.lstart::time < hc.opens or r.lend::time > hc.closes)
     )"""
    new = """          and (hc.opens is null or hc.closes is null or r.lstart::time < hc.opens or r.lend::time > hc.closes)
     ))"""
    assert t.count(old) == 1; t = t.replace(old, new)
    return t


def business_open(t):
    start = t.index("declare\n")
    return t[:start] + r"""declare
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
end $function$"""


def save_hours(t):
    old = "    if v_close <= v_open then raise exception 'CLOSES_BEFORE_OPENS'; end if;"
    new = ("    if v_close = v_open or v_open = time '24:00' then raise exception 'CLOSES_BEFORE_OPENS'; end if;"
           "   -- earlier than opening: the next morning (F6); opening at 24:00 leaves no time")
    assert t.count(old) == 1; t = t.replace(old, new)
    old = """  if exists (select 1 from jsonb_array_elements(p_hours) with ordinality a(v, i), jsonb_array_elements(p_hours) with ordinality b(v, i)
              where a.i < b.i and (a.v ->> 'weekday')::int = (b.v ->> 'weekday')::int
                and (a.v ->> 'opens')::time < (b.v ->> 'closes')::time and (b.v ->> 'opens')::time < (a.v ->> 'closes')::time) then"""
    new = """  -- overlaps on a reference week (Sunday 3 Jan 2027), past midnight and from Saturday into Sunday too
  if exists (with x as (select a.i, date '2027-01-03' + (a.v ->> 'weekday')::int d, (a.v ->> 'opens')::time o, (a.v ->> 'closes')::time c
                          from jsonb_array_elements(p_hours) with ordinality a(v, i)),
                  r as (select i, tsrange(d + o, case when c >= time '23:59' then (d + 1)::timestamp when c <= o then (d + 1) + c else d + c end) w from x),
                  wk as (select i, w from r union all select i, tsrange(lower(w) + interval '7 days', upper(w) + interval '7 days') from r)
             select 1 from r a join wk b on a.i <> b.i and a.w && b.w) then"""
    assert t.count(old) == 1; t = t.replace(old, new)
    return t


REPLACED = [
    ('public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)', slots),
    ('public.zella_business_open(uuid,timestamp with time zone)', business_open),
    ('public.zella_save_business_hours(uuid,jsonb)', save_hours),
]
AFTER = r"""
revoke all on function public.zella_open_ranges(uuid, date, date) from public, anon, authenticated;
revoke all on function public.zella_wall_instants(tsrange, text) from public, anon, authenticated;
"""
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_overnight_hours.sql: puts back zella_available_slots, zella_business_open and
-- zella_save_business_hours exactly as they were, drops zella_open_ranges, zella_wall_instants and the check
-- business_hours_not_empty, and puts back business_hours_check (closes > opens). Refuses (ROLLBACK_BLOCKED) while any business has hours past
-- midnight stored, since the old check can't hold them and no row is deleted (DB-4): the owner changes those hours
-- first. Refuses (ROLLBACK_DRIFT) when a function has changed since. Safe to run twice.
"""
ROLLBACK_FIRST = r"""
do $$
begin
  if exists (select 1 from public.business_hours where closes <= opens) then
    raise exception 'ROLLBACK_BLOCKED: % opening hours run past midnight; change them before rolling back', (select count(*) from public.business_hours where closes <= opens);
  end if;
end $$;
"""
ROLLBACK = r"""
drop function if exists public.zella_open_ranges(uuid, date, date);
drop function if exists public.zella_wall_instants(tsrange, text);
alter table public.business_hours drop constraint if exists business_hours_not_empty;
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_hours'::regclass and conname = 'business_hours_check') then
    alter table public.business_hours add constraint business_hours_check check (closes > opens);
  end if;
end $$;
"""
