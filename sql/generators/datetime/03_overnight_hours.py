NAME = 'zella_overnight_hours'
HEADER = r"""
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
"""
NEEDS = [('public.zella_offset_instant(text)', 'sql/zella_ai_dates.sql')]
ADDED_SIGS = ['public.zella_open_ranges(uuid,date,date)']
ADDED = r"""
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
"""


def slots(t):
    old = "  select exists (select 1 from public.business_hours h where h.business_id = p_business_id) into v_has_hours;  -- hours\n"
    new = old + ("  if v_has_hours then   -- the business's open time, past midnight too (F6)\n"
                 "    v_open := public.zella_open_ranges(p_business_id, (greatest(p_from, now()) at time zone v_tz)::date - 1, (p_to at time zone v_tz)::date + 1);\n"
                 "  end if;\n")
    assert t.count(old) == 1; t = t.replace(old, new)
    old = "  v_has_hours boolean;\n"
    assert t.count(old) == 1; t = t.replace(old, old + "  v_open tsmultirange;\n")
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
           v_open @> tsrange(r.lstart, r.lend)"""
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
end $function$"""


def save_hours(t):
    old = "    if v_close <= v_open then raise exception 'CLOSES_BEFORE_OPENS'; end if;"
    new = "    if v_close = v_open then raise exception 'CLOSES_BEFORE_OPENS'; end if;   -- earlier than opening: the next morning (F6)"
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
"""
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_overnight_hours.sql: puts back zella_available_slots, zella_business_open and
-- zella_save_business_hours exactly as they were, drops zella_open_ranges and the check business_hours_not_empty, and
-- puts back business_hours_check (closes > opens). Refuses (ROLLBACK_BLOCKED) while any business has hours past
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
alter table public.business_hours drop constraint if exists business_hours_not_empty;
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_hours'::regclass and conname = 'business_hours_check') then
    alter table public.business_hours add constraint business_hours_check check (closes > opens);
  end if;
end $$;
"""
