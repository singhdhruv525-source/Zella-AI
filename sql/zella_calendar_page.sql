-- Zella Voice: the CRM's Calendar (REQ-CRM-08, REQ-CRM-10, REQ-APT-02; the page the owner approved on 24 Dec 2026).
-- Rules DB-3 (version guards), NN-1 and TEN-5 (one business only), NN-6 (the database decides), COM-3 (when a customer may be written to),
-- SCL-1 (the server counts). Purpose: what the Calendar shows, in one round trip each, by the rules booking itself keeps:
--   zella_calendar_range     up to 14 days: hours, bookings (a request, a planned visit, a canceled one with their state; a hold that ran out isn't
--                            shown), blocked times and tables, which calendar a busy time came from, whether the owner allows booking over another.
--   zella_calendar_days      up to 42 days: how many are booked and how full the day is (booked time over the time people, or tables, work).
--   zella_calendar_openings  one day's free times of half an hour or more, per person or per table. Each can be booked as it is.
--   zella_calendar_waiting   requests to approve and people waiting for a time, with the first time that fits them in three weeks.
--   zella_waitlist_offer     a person on the team offers one waiting person one time. It sends nothing itself: it queues the offer's text.
-- The first four only read, for every member, never a phone number or an email address. They are security definer with their own checks, because
-- row security on 200,000 bookings asks the same question for every row. Nothing that exists is replaced; one small index is added.
-- Needs: zella_clients (its gate and its words), zella_slot_seconds (the version of zella_available_slots this agrees with).
-- Verify: tests/calendar_page/run.sh (isolated database only). Rollback: sql/rollback/zella_calendar_page_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
/*mine*/
  ('public.zella_calendar_words(text,integer)', 'f9f2895df3b2abc537dec54e9f6d6cae'),
  ('public.zella_calendar_place(text)', '8af49156ab9d3a4b4997080e7781197a'),
  ('public.zella_calendar_hours(uuid,date[])', '02b2ae22ce0ce49cc7ad48063a90d4a5'),
  ('public.zella_calendar_work(uuid,date[],uuid)', '326b2ec648b439cd86665e486c1e78a5'),
  ('public.zella_calendar_free(uuid,date[],uuid)', '07b6b8a0c025cff51e98ac91cb947c0b'),
  ('public.zella_calendar_range(uuid,date,date,uuid)', '7d84356d26afbff01d0a99b54a44027c'),
  ('public.zella_calendar_days(uuid,date,date,uuid)', '8ea2667b6366f715cf3568037d87bcff'),
  ('public.zella_calendar_openings(uuid,date)', 'ab2194660d33647fb1eab0fde5ee2d72'),
  ('public.zella_calendar_waiting(uuid)', '5447c12746c6daacbe165c80e0d25f82'),
  ('public.zella_waitlist_offer(uuid,timestamp with time zone,uuid)', '5f04ae4fcea65e2b159d7f8ffa4af98d')
/*end*/ $$;

do $$
declare v_mine integer; v_there integer; r record;
begin
  for r in select * from (values
/*deps*/
  ('public.zella_clients_gate(uuid)', 'a0ea02c09ed13b8c40edc66458d78310'),
  ('public.zella_client_words(text,integer)', '9ad495f9e65820b0e425215dd0f5badd'),
  ('public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)', '49c6a1e66052b9c5fb500fb652d2602b'),
  ('public.zella_open_ranges(uuid,date,date)', 'de1e8f3aa98839471809f4d793424d15'),
  ('public.zella_wall_instants(tsrange,text)', '14d43f26b5fda7ec23aef8e7835f62c6'),
  ('public.zella_subject_time_zone(uuid,uuid)', '2807ee58552e0d33dd84c1eab7ed3663'),
  ('public.zella_booking_buffer(uuid)', '799a7511e23846939532e082d6d2a7e1'),
  ('public.zella_booking_lock(uuid)', '058c4866ea86d5efdc0b4ceace321772'),
  ('public.zella_appointment_holds_time(text,text,timestamp with time zone)', '93f601f8d27bb7245813f044be45a922'),
  ('public.zella_table_mode(uuid)', '979d739192527766843a57904f93cf27'),
  ('public.zella_pick_tables(uuid,integer,timestamp with time zone,timestamp with time zone,uuid,text,text[])', '1e45efbea75b632a29aa1e26cf9f5c9a'),
  ('public.zella_can_edit(uuid)', '15313da361cafa0399f81d2c674a9b6d'),
  ('public.zella_mfa_satisfied()', '2a448f1e76356f4cf38478127cc83ce3'),
  ('public.zella_capability_on(uuid,text)', '176916ee9a02ba094dc80e7b661690af'),
  ('public.zella_require_capability(uuid,text)', '0780bb87c2332ce7e36b5ab726d19721'),
  ('public.zella_channel_supported(text,text)', 'b6afb8715a4dadf5a37a2fe98f35a514'),
  ('public.zella_contact_window(text,uuid,uuid,timestamp with time zone,uuid,time without time zone,time without time zone)', '4f90f61f7b64b1423e7500e6cf5a68ec'),
  ('public.zella_digits(text)', '6acee139ab7b068e36e2f84013d28651'),
  ('public.zella_offer_slot(uuid,timestamp with time zone,timestamp with time zone,uuid,uuid)', '916c1e48c4d6b88070088ee767b39a48'),
  ('public.zella_accept_waitlist_offer(uuid)', 'accf21195735361d9f25a8a3d3dc715d')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want), count(*) filter (where to_regprocedure(sig) is not null) into v_mine, v_there from pg_temp.mine();
  if v_there <> 0 and v_mine <> (select count(*) from pg_temp.mine()) then raise exception 'VERSION_MISMATCH: a function of this name is not this file''s'; end if;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 0. Requests waiting, without reading a business's whole history
create index if not exists appointments_requested_idx on public.appointments (business_id, start_time) where booking_state = 'requested' and status in ('scheduled', 'confirmed');

---------------------------------------------------------------------------------------------------------------------
-- 1. The rules every answer shares. Not callable by anyone signed in.
-- Words somebody typed, as the page may show them: zella_client_words (no phone number, one line, cut short), and no email address.
create or replace function public.zella_calendar_words(p_text text, p_max integer) returns text
language sql immutable set search_path = public as $$
  select public.zella_client_words(regexp_replace(p_text, '[^\s@,;<>()]+@[^\s@,;<>()]+\.[^\s@,;<>()]+', '', 'g'), p_max)
$$;
-- A place: the same, but only a number written as a phone number goes, so a street number, a suite and a nine digit ZIP code stay.
create or replace function public.zella_calendar_place(p_text text) returns text
language sql immutable set search_path = public as $$
  select nullif(btrim(left(btrim(regexp_replace(regexp_replace(regexp_replace(coalesce(p_text, ''), '[^\s@,;<>()]+@[^\s@,;<>()]+\.[^\s@,;<>()]+', '', 'g'),
    '(?<![\d+])(\+\d([\s().-]*\d){7,14}|(1[\s.-]*)?(\(\d{3}\)|\d{3})[\s.-]*\d{3}[\s.-]*\d{4})(?!\d)', '', 'g'), '\s+', ' ', 'g')), 200)), '')
$$;
-- Is the business open that day, and its hours in minutes from midnight (1560: until 2 AM the next morning). A closure of the day wins
-- over the weekly hours; with none written it is Monday to Friday, 9 to 5, as zella_available_slots has it. Staff with hours of their own
-- open the day too.
create or replace function public.zella_calendar_hours(p_business_id uuid, p_days date[]) returns table (day date, closed boolean, opens integer, closes integer, label text)
language sql stable security definer set search_path = public as $$
  with d as (select distinct x d, extract(dow from x)::smallint dow, lower(to_char(x, 'dy')) dy from unnest(p_days) x),
  shut as (select d.d, bool_or(c.opens is null or c.closes is null) whole, max(c.opens) o, min(c.closes) c, string_agg(distinct nullif(btrim(c.label), ''), ', ') label
             from d join public.business_closures c on c.business_id = p_business_id and d.d between c.starts_on and c.ends_on group by d.d),
  spans as (
    select d.d, h.opens o, case when h.closes >= time '23:59' then interval '24 hours' when h.closes <= h.opens then h.closes::interval + interval '24 hours' else h.closes::interval end c
      from d join public.business_hours h on h.business_id = p_business_id and h.weekday = d.dow where not exists (select 1 from shut s where s.d = d.d)
    union all select s.d, s.o, s.c::interval from shut s where not s.whole and s.o < s.c and exists (select 1 from public.business_hours h where h.business_id = p_business_id)
    union all select d.d, greatest(time '09:00', s.o), least(time '17:00', s.c)::interval from d left join shut s on s.d = d.d
     where d.dow between 1 and 5 and not coalesce(s.whole, false) and not exists (select 1 from public.business_hours h where h.business_id = p_business_id)
    union all select d.d, greatest(coalesce(nullif(m.w ->> 'start', '')::time, time '09:00'), s.o), least(coalesce(nullif(m.w ->> 'end', '')::time, time '17:00'), s.c)::interval
      from d cross join lateral (select t.working_hours -> d.dy w from public.staff_members t where t.business_id = p_business_id and t.is_active and t.working_hours <> '{}') m left join shut s on s.d = d.d
     where coalesce((m.w ->> 'on')::boolean, false) and not coalesce(s.whole, false))
  select d.d, count(x.o) = 0, (extract(epoch from min(x.o)) / 60)::integer, (extract(epoch from max(x.c)) / 60)::integer, public.zella_calendar_words(s.label, 160)
    from d left join spans x on x.d = d.d and x.o::interval < x.c left join shut s on s.d = d.d group by d.d, s.label
$$;

-- When each person can work on each day (breaks and closures taken out; blocks and bookings not yet), as zella_available_slots decides it. A
-- business with no active staff has one row without a person. A day is midnight to midnight on the business's clock, whatever its length.
create or replace function public.zella_calendar_work(p_business_id uuid, p_days date[], p_staff_id uuid default null) returns table (staff_id uuid, staff_name text, place integer, day date, works tstzmultirange)
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_subject_time_zone(p_business_id, null); v_hours boolean := exists (select 1 from public.business_hours h where h.business_id = p_business_id);
  v_open tstzmultirange := '{}';
begin
  if cardinality(p_days) is null or cardinality(p_days) = 0 then return; end if;
  if v_hours then select public.zella_open_ranges(p_business_id, min(x) - 1, max(x) + 1) into v_open from unnest(p_days) x; end if;
  return query
  with people as (
    select s.id, s.name, row_number() over (order by s.sort_order, s.name, s.id)::integer n, s.working_hours w from public.staff_members s
     where s.business_id = p_business_id and s.is_active and (p_staff_id is null or s.id = p_staff_id)
    union all select null, null, 1, '{}'::jsonb where not exists (select 1 from public.staff_members s where s.business_id = p_business_id and s.is_active)),
  d as (select distinct x d, tstzmultirange(tstzrange(x::timestamp at time zone v_tz, (x + 1)::timestamp at time zone v_tz)) win from unnest(p_days) x),
  shut as (select d.d, bool_or(c.opens is null or c.closes is null) whole, max(c.opens) o, min(c.closes) c
             from d join public.business_closures c on c.business_id = p_business_id and d.d between c.starts_on and c.ends_on group by d.d),
  own as (   -- a person's own hours, or 9 to 5 on weekdays where nothing is written
    select p.id, p.name, p.n, d.d, d.win, greatest(case when p.w = '{}' then time '09:00' else coalesce(nullif(k.h ->> 'start', '')::time, time '09:00') end, s.o) f,
           least(case when p.w = '{}' then time '17:00' else coalesce(nullif(k.h ->> 'end', '')::time, time '17:00') end, s.c) t,
           nullif(k.h ->> 'break_start', '')::time bf, nullif(k.h ->> 'break_end', '')::time bt,
           case when p.w = '{}' then extract(isodow from d.d) <= 5 else coalesce((k.h ->> 'on')::boolean, false) end and not coalesce(s.whole, false) works
      from people p cross join d cross join lateral (select coalesce(p.w -> lower(to_char(d.d, 'dy')), '{}') h) k left join shut s on s.d = d.d
     where p.w <> '{}' or not v_hours)
  select p.id, p.name, p.n, d.d, v_open * d.win from people p cross join d where p.w = '{}' and v_hours
  union all
  select o.id, o.name, o.n, o.d, case when not o.works or o.f >= o.t then '{}'
           when o.bf < o.bt then public.zella_wall_instants(tsrange(o.d + o.f, o.d + o.t), v_tz) - public.zella_wall_instants(tsrange(o.d + o.bf, o.d + o.bt), v_tz)
           else public.zella_wall_instants(tsrange(o.d + o.f, o.d + o.t), v_tz) end from own o;
end $$;

-- What is still free from now on: each person's (or, where the business seats people at tables, each table's) time minus blocks and the bookings
-- that hold time, with the gap kept between bookings. The same answer as zella_available_slots (tests/calendar_page compares them minute by
-- minute), in one read for many days; it leaves out one more thing, a person on another booking's crew, which booking would refuse.
create or replace function public.zella_calendar_free(p_business_id uuid, p_days date[], p_staff_id uuid default null) returns table (staff_id uuid, staff_name text, table_id uuid, place integer, day date, free tstzmultirange)
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_subject_time_zone(p_business_id, null); v_tables boolean := public.zella_table_mode(p_business_id);
  v_gap interval := make_interval(mins => public.zella_booking_buffer(p_business_id)); v_from timestamptz; v_to timestamptz;
begin
  if cardinality(p_days) is null or cardinality(p_days) = 0 then return; end if;
  select greatest(now(), min(x)::timestamp at time zone v_tz), (max(x) + 1)::timestamp at time zone v_tz into v_from, v_to from unnest(p_days) x;
  if v_from >= v_to then return; end if;
  return query
  with held as materialized (   -- a booking longer than two months is not expected
    select a.staff_id s, a.crew_staff_ids crew, a.table_ids tables, a.start_time f, a.end_time t, a.in_service_at served from public.appointments a
     where a.business_id = p_business_id and a.status in ('scheduled', 'confirmed') and a.start_time < v_to + v_gap and a.start_time > v_from - interval '62 days' and a.end_time > a.start_time
       and (a.end_time + v_gap > v_from or a.in_service_at is not null) and public.zella_appointment_holds_time(a.status, a.booking_state, a.hold_expires_at)),
  blocks as materialized (select b.staff_id s, tstzmultirange(tstzrange(b.start_time, b.end_time)) r from public.blocked_times b
     where b.business_id = p_business_id and b.resource_id is null and b.start_time < v_to and b.end_time > v_from),
  shut as (select coalesce(range_agg(r), '{}') r from blocks where s is null),
  busy as (select x.s, range_agg(x.r) r from (
      select b.s, b.r from blocks b where b.s is not null
      union all select h.s, tstzmultirange(tstzrange(h.f - v_gap, h.t + v_gap)) from held h where h.s is not null and not v_tables
      union all select c, tstzmultirange(tstzrange(h.f, h.t)) from held h cross join lateral unnest(h.crew) c) x group by x.s),
  alone as (select coalesce(range_agg(tstzmultirange(tstzrange(h.f - v_gap, h.t + v_gap))), '{}') r from held h where not v_tables),   -- no staff: every booking counts
  people as (
    select w.staff_id, w.staff_name, w.place, w.day, (w.works * tstzmultirange(tstzrange(now(), null))) - shut.r - case when w.staff_id is null then alone.r else coalesce(b.r, '{}') end free
      from public.zella_calendar_work(p_business_id, p_days, p_staff_id) w cross join shut cross join alone left join busy b on b.s = w.staff_id)
  select p.staff_id, p.staff_name, null::uuid, p.place, p.day, p.free from people p where not v_tables and not isempty(p.free)
  union all
  select null, null, t.id, t.n, p.day, (p.free * tstzmultirange(tstzrange(case when t.dirty then now() + interval '15 minutes' else now() end, null))) - t.r
    from (select distinct x.day, x.free from people x where v_tables and not isempty(x.free)) p
    cross join (select rt.id, row_number() over (order by rt.position, rt.name, rt.id)::integer n, exists (select 1 from public.table_states ts where ts.table_id = rt.id) dirty,
                  coalesce((select range_agg(tstzmultirange(tstzrange(h.f - v_gap, case when h.served is not null then greatest(h.t, now()) else h.t end + v_gap))) from held h where rt.id = any (h.tables)), '{}')
                  + coalesce((select range_agg(tstzmultirange(tstzrange(b.starts_at, b.ends_at))) from public.table_blocks b where b.table_id = rt.id and b.starts_at < v_to and b.ends_at > greatest(v_from, b.starts_at)), '{}') r
                  from public.restaurant_tables rt where v_tables and rt.business_id = p_business_id and rt.active) t;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 2. The days on screen: hours, bookings, blocks
create or replace function public.zella_calendar_range(p_business_id uuid, p_from date, p_to date, p_staff_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); v_from timestamptz; v_to timestamptz; v_out jsonb;
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 13 or p_from not between date '2000-01-01' and date '2100-01-01' then raise exception 'BAD_RANGE' using errcode = '22023'; end if;
  v_from := p_from::timestamp at time zone v_tz; v_to := (p_to + 1)::timestamp at time zone v_tz;
  with b as materialized (
    select a.* from public.appointments a
     where a.business_id = p_business_id and a.status in ('scheduled', 'confirmed', 'completed', 'cancelled', 'no_show') and a.start_time < v_to and a.start_time > v_from - interval '62 days'
       and (a.end_time > v_from or a.start_time >= v_from) and (p_staff_id is null or a.staff_id = p_staff_id or p_staff_id = any (a.crew_staff_ids))
       and not (a.booking_state = 'tentative' and a.status in ('scheduled', 'confirmed') and coalesce(a.hold_expires_at, 'infinity') < now())
     order by a.start_time, a.id limit 1501),
  shown as (select * from b order by start_time, id limit 1500)
  select jsonb_build_object('time_zone', v_tz,
    'book_anyway', exists (select 1 from public.business_book_anyway o where o.business_id = p_business_id),
    'calendars', coalesce((select jsonb_agg(c.provider order by c.provider) from public.calendar_connections c where c.business_id = p_business_id and c.status = 'active'), '[]'),
    'days', (select jsonb_agg(jsonb_build_object('day', h.day, 'closed', h.closed, 'opens', lpad((h.opens / 60)::text, 2, '0') || ':' || lpad((h.opens % 60)::text, 2, '0'),
               'closes', lpad((h.closes / 60)::text, 2, '0') || ':' || lpad((h.closes % 60)::text, 2, '0'), 'label', h.label) order by h.day)
               from public.zella_calendar_hours(p_business_id, array(select p_from + i from generate_series(0, p_to - p_from) i)) h),
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'customer_id', a.customer_id, 'first_name', public.zella_calendar_words(c.first_name, 80), 'last_name', public.zella_calendar_words(c.last_name, 80),
               'company_name', public.zella_calendar_words(c.company_name, 120), 'title', coalesce(public.zella_calendar_words(a.title, 160), 'Appointment'), 'appointment_type', public.zella_calendar_words(a.appointment_type, 120),
               'status', a.status, 'booking_state', coalesce(a.booking_state, 'confirmed'), 'start_time', a.start_time, 'end_time', a.end_time, 'staff_id', a.staff_id, 'table_ids', coalesce(to_jsonb(a.table_ids), '[]'),
               'resource_ids', coalesce(to_jsonb(a.resource_ids), '[]'), 'resources', case when a.resource_ids is null then '[]' else
                 (select coalesce(jsonb_agg(public.zella_calendar_words(r.name, 80) order by r.sort_order, r.name), '[]') from public.resources r where r.business_id = p_business_id and r.id = any (a.resource_ids)) end,
               'party_size', a.party_size, 'location', coalesce(public.zella_calendar_place(a.location), public.zella_calendar_place(c.address)), 'checked_in_at', a.checked_in_at,
               'planned', a.booking_state = 'tentative' and coalesce(a.metadata ->> 'planned', '') = 'true', 'by_ai', coalesce(a.metadata ->> 'source', '') in ('zella', 'ai_receptionist', 'ai_call'),
               'repeats', a.metadata ? 'recurring_plan_id', 'synced', a.external_event_id is not null, 'conflict', a.conflict_note is not null) order by a.start_time, a.id), '[]')
               from shown a left join public.customers c on c.id = a.customer_id and c.business_id = p_business_id),
    'blocks', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'title', public.zella_calendar_words(x.title, 120), 'reason', public.zella_calendar_words(x.reason, 300), 'start_time', x.f, 'end_time', x.t, 'all_day', x.all_day,
               'staff_id', x.staff_id, 'resource_id', x.resource_id, 'table_id', x.table_id, 'from_calendar', x.provider) order by x.f, x.id), '[]') from (
        select t.id, t.title, t.reason, t.start_time f, t.end_time t, t.all_day, t.staff_id, t.resource_id, null::uuid table_id, k.provider
          from public.blocked_times t left join public.calendar_connections k on k.id = t.connection_id and k.business_id = p_business_id
         where t.business_id = p_business_id and t.start_time < v_to and t.end_time > v_from and (p_staff_id is null or t.staff_id is null or t.staff_id = p_staff_id)
        union all
        select t.id, coalesce(t.reason, 'Blocked'), null, t.starts_at, t.ends_at, false, null, null, t.table_id, null from public.table_blocks t
         where t.business_id = p_business_id and t.starts_at < v_to and t.ends_at > v_from
        order by 4, 1 limit 1500) x),
    'more', (select count(*) > 1500 from b))
  into v_out;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 3. How full each day is
create or replace function public.zella_calendar_days(p_business_id uuid, p_from date, p_to date, p_staff_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); v_from timestamptz; v_to timestamptz; v_tables integer := 0; v_days date[]; v_out jsonb;
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 41 or p_from not between date '2000-01-01' and date '2100-01-01' then raise exception 'BAD_RANGE' using errcode = '22023'; end if;
  v_from := p_from::timestamp at time zone v_tz; v_to := (p_to + 1)::timestamp at time zone v_tz; v_days := array(select p_from + i from generate_series(0, p_to - p_from) i);
  if public.zella_table_mode(p_business_id) then select count(*) into v_tables from public.restaurant_tables t where t.business_id = p_business_id and t.active; end if;
  with b as (
    select (a.start_time at time zone v_tz)::date d, count(*) n, coalesce(sum(a.party_size), 0) guests,
           sum(extract(epoch from greatest(a.end_time - a.start_time, interval '0')) * case when v_tables > 0 then greatest(1, coalesce(cardinality(a.table_ids), 1)) else 1 end) taken
      from public.appointments a
     where a.business_id = p_business_id and a.status in ('scheduled', 'confirmed', 'completed') and a.start_time >= v_from and a.start_time < v_to and coalesce(a.booking_state, 'confirmed') <> 'requested'
       and not (a.booking_state = 'tentative' and a.status <> 'completed' and coalesce(a.hold_expires_at, 'infinity') < now()) and (p_staff_id is null or a.staff_id = p_staff_id or p_staff_id = any (a.crew_staff_ids))
     group by 1),
  blocks as materialized (select t.staff_id s, tstzmultirange(tstzrange(t.start_time, t.end_time)) r from public.blocked_times t where t.business_id = p_business_id and t.resource_id is null and t.start_time < v_to and t.end_time > v_from),
  shut as (select coalesce(range_agg(r), '{}') r from blocks where s is null), away as (select s, range_agg(r) r from blocks where s is not null group by s),
  work as (select w.day, w.works - shut.r - coalesce(a.r, '{}') r from public.zella_calendar_work(p_business_id, v_days, p_staff_id) w cross join shut left join away a on a.s = w.staff_id),
  room as (select x.day, sum(extract(epoch from upper(u) - lower(u))) * case when v_tables > 0 then v_tables else 1 end secs
             from (select w.day, case when v_tables > 0 then range_agg(w.r) end one, null::tstzmultirange each from work w where v_tables > 0 group by w.day
                   union all select w.day, null, w.r from work w where v_tables = 0) x cross join lateral unnest(coalesce(x.one, x.each)) u group by x.day)
  select jsonb_agg(jsonb_build_object('day', h.day, 'booked', coalesce(b.n, 0), 'guests', coalesce(b.guests, 0),
           'full', case when room.secs > 0 then least(100, round(100 * coalesce(b.taken, 0) / room.secs))::integer end, 'closed', h.closed, 'label', h.label) order by h.day)
    into v_out from public.zella_calendar_hours(p_business_id, v_days) h left join b on b.d = h.day left join room on room.day = h.day;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 4. The open times of a day: half an hour or more, from the next quarter hour on
create or replace function public.zella_calendar_openings(p_business_id uuid, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); v_out jsonb;
begin
  if p_day is null or p_day not between date '2000-01-01' and date '2100-01-01' then raise exception 'BAD_RANGE' using errcode = '22023'; end if;
  with r as (
    select distinct f.staff_id, f.table_id, f.place, x.at, upper(u) until from public.zella_calendar_free(p_business_id, array[p_day]) f cross join lateral unnest(f.free) u
     cross join lateral (select to_timestamp(ceil(extract(epoch from lower(u)) / 900) * 900) at) x
     where f.place <= 100 and upper(u) - x.at >= interval '30 minutes')
  select coalesce(jsonb_agg(jsonb_build_object('staff_id', r.staff_id, 'table_id', r.table_id, 'start', r.at, 'end', r.until) order by r.place, r.at), '[]') into v_out from r
   where not exists (select 1 from r o where o.table_id = r.table_id and o.at <= r.at and o.until >= r.until and (o.at, o.until) <> (r.at, r.until));   -- a table free twice, by two people's hours
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 5. What waits for the team: requests to approve, and people waiting for a time
create or replace function public.zella_calendar_waiting(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); v_tables boolean := public.zella_table_mode(p_business_id); v_today date := (now() at time zone v_tz)::date; v_offers boolean; v_out jsonb;
begin
  v_offers := not v_tables and public.zella_can_edit(p_business_id) and public.zella_capability_on(p_business_id, 'waitlist')
    and exists (select 1 from public.automations a where a.business_id = p_business_id and a.trigger_type = 'waitlist_offer' and a.status = 'active' and public.zella_channel_supported('waitlist_offer', a.trigger_config ->> 'channel'))
    and exists (select 1 from public.businesses b where b.id = p_business_id and b.suspended_at is null and b.cancelled_at is null);
  with asked as (select a.*, count(*) over () total from public.appointments a where a.business_id = p_business_id and a.booking_state = 'requested' and a.status in ('scheduled', 'confirmed')
                  order by a.start_time < now(), a.start_time, a.id limit 50),
  line as (select e.*, count(*) over () total from public.waitlist_entries e where e.business_id = p_business_id and e.status in ('waiting', 'offered') order by e.created_at, e.id limit 50),
  free as materialized (
    select f.staff_id, f.staff_name, f.table_id, f.place, range_agg(f.free) r from public.zella_calendar_free(p_business_id, array(
        select distinct x from (select ((a.start_time at time zone v_tz)::date + i) x from asked a cross join generate_series(0, 1) i where a.start_time > now() and a.start_time < now() + interval '400 days'
                                union all select v_today + i from generate_series(0, 21) i where exists (select 1 from line)) d)) f group by 1, 2, 3, 4),
  fits as (
    select e.id, g.at, g.staff_id, g.staff_name from line e cross join lateral (
      select x.at, f.staff_id, f.staff_name from free f cross join lateral unnest(f.r) u
       cross join lateral (select to_timestamp(ceil(extract(epoch from greatest(lower(u), coalesce(e.earliest_at, lower(u)))) / 900) * 900) at) x
       left join public.restaurant_tables t on t.id = f.table_id
       where x.at + make_interval(mins => e.duration_minutes) <= least(upper(u), coalesce(e.latest_at, 'infinity'))
         and (e.staff_id is null or f.staff_id is null or f.staff_id = e.staff_id) and (f.table_id is null or coalesce(e.party_size, 1) between t.min_party and t.max_party)
       order by x.at, f.place limit 1) g)
  select jsonb_build_object(
    'requests', jsonb_build_object('n', coalesce((select max(total) from asked), 0), 'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'customer_id', a.customer_id,
        'first_name', public.zella_calendar_words(c.first_name, 80), 'last_name', public.zella_calendar_words(c.last_name, 80), 'title', coalesce(public.zella_calendar_words(a.title, 160), 'Appointment'), 'start_time', a.start_time,
        'minutes', greatest(5, round(extract(epoch from a.end_time - a.start_time) / 60))::integer, 'staff_id', a.staff_id, 'staff_name', public.zella_calendar_words(s.name, 80), 'party_size', a.party_size, 'asked_at', a.created_at,
        'how', case when a.metadata ->> 'source' = 'ai_call' or exists (select 1 from public.callbacks k where k.business_id = p_business_id and k.appointment_id = a.id and k.call_id is not null) then 'call' end,
        'by_ai', coalesce(a.metadata ->> 'source', '') in ('zella', 'ai_receptionist', 'ai_call'),
        'open', a.start_time > now() and extract(epoch from a.start_time)::bigint % 300 = 0 and exists (select 1 from free f where f.r @> tstzrange(a.start_time, greatest(a.end_time, a.start_time + interval '5 minutes')) and (a.staff_id is null or f.staff_id is null or f.staff_id = a.staff_id))
          and (not v_tables or (a.party_size is not null and public.zella_pick_tables(p_business_id, a.party_size, a.start_time, greatest(a.end_time, a.start_time + interval '5 minutes'), a.id) is not null)))
        order by a.start_time < now(), a.start_time, a.id), '[]') from asked a left join public.customers c on c.id = a.customer_id and c.business_id = p_business_id left join public.staff_members s on s.id = a.staff_id and s.business_id = p_business_id)),
    'waitlist', jsonb_build_object('n', coalesce((select max(total) from line), 0), 'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'customer_id', e.customer_id,
        'first_name', public.zella_calendar_words(c.first_name, 80), 'last_name', public.zella_calendar_words(c.last_name, 80), 'title', public.zella_calendar_words(e.title, 160), 'minutes', e.duration_minutes, 'earliest_at', e.earliest_at,
        'latest_at', e.latest_at, 'staff_id', e.staff_id, 'staff_name', public.zella_calendar_words(s.name, 80), 'party_size', e.party_size, 'notes', public.zella_calendar_words(e.notes, 500), 'status', e.status, 'offered_start', e.offered_start,
        'offer_expires_at', e.offer_expires_at, 'fits', case when g.at is not null then jsonb_build_object('start', g.at, 'staff_id', g.staff_id, 'staff_name', g.staff_name) end,
        'can_offer', v_offers and e.status = 'waiting' and g.at is not null and not coalesce(c.do_not_contact, false) and public.zella_digits(c.phone) is not null
          and public.zella_contact_window(case when g.at <= now() + interval '24 hours' then 'offer' else 'service' end, p_business_id, e.customer_id, now()) < g.at)
        order by e.created_at, e.id), '[]') from line e left join fits g on g.id = e.id left join public.customers c on c.id = e.customer_id and c.business_id = p_business_id left join public.staff_members s on s.id = e.staff_id and s.business_id = p_business_id)))
  into v_out;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 6. A person on the team offers one waiting person one time. The rules are zella_offer_slot's (the automation, its minutes to answer, the
-- contact window, one text per offer, never someone who asked not to be contacted); nothing is reserved until they say yes. Locks in the order
-- zella_accept_waitlist_offer takes them: the entry, then the business's bookings. Accepting can't seat a party (it books without its size), so
-- a business that works with tables offers from its Tables page instead.
create or replace function public.zella_waitlist_offer(p_entry_id uuid, p_start timestamptz, p_staff_id uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_business uuid; e public.waitlist_entries; v_auto record; v_slot record; c record; v_due timestamptz; v_until timestamptz; v_staff uuid;
begin
  select w.business_id into v_business from public.waitlist_entries w where w.id = p_entry_id;
  if v_business is null or not public.zella_can_edit(v_business) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  select * into e from public.waitlist_entries where id = p_entry_id and business_id = v_business for update;
  if not found then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  perform public.zella_require_capability(e.business_id, 'waitlist');
  if e.status <> 'waiting' then raise exception 'NOT_WAITING'; end if;
  if p_start is null or extract(epoch from p_start)::numeric % 300 <> 0 then raise exception 'BAD_TIME' using errcode = '22023'; end if;
  if p_start <= now() then raise exception 'TOO_LATE'; end if;
  select a.trigger_config into v_auto from public.automations a where a.business_id = e.business_id and a.trigger_type = 'waitlist_offer' and a.status = 'active' limit 1;
  if not found or not public.zella_channel_supported('waitlist_offer', v_auto.trigger_config ->> 'channel') or public.zella_table_mode(e.business_id)
     or not exists (select 1 from public.businesses b where b.id = e.business_id and b.suspended_at is null and b.cancelled_at is null) then raise exception 'OFFERS_OFF'; end if;
  if (e.earliest_at is not null and p_start < e.earliest_at) or (e.latest_at is not null and p_start + make_interval(mins => e.duration_minutes) > e.latest_at)
     or (e.staff_id is not null and p_staff_id is not null and p_staff_id <> e.staff_id) then raise exception 'NOT_ASKED_FOR'; end if;
  select k.do_not_contact, k.phone into c from public.customers k where k.id = e.customer_id and k.business_id = e.business_id;
  if coalesce(c.do_not_contact, false) or public.zella_digits(c.phone) is null then raise exception 'NOT_REACHABLE'; end if;
  perform public.zella_booking_lock(e.business_id);
  v_staff := coalesce(p_staff_id, e.staff_id);
  select s.* into v_slot from public.zella_available_slots(e.business_id, p_start, p_start, e.duration_minutes, v_staff, 5, 1, null) s limit 1;
  if v_slot.slot_start is distinct from p_start then raise exception 'SLOT_TAKEN'; end if;
  v_due := public.zella_contact_window(case when p_start <= now() + interval '24 hours' then 'offer' else 'service' end, e.business_id, e.customer_id, now());
  if v_due >= p_start then raise exception 'TOO_LATE'; end if;
  v_until := v_due + make_interval(mins => coalesce((v_auto.trigger_config ->> 'offer_minutes')::integer, 30));
  update public.waitlist_entries set status = 'offered', offered_start = v_slot.slot_start, offered_end = v_slot.slot_end, offered_staff_id = v_slot.staff_id, offer_expires_at = v_until where id = e.id;
  update public.followup_tasks set status = 'cancelled', outcome = 'offer_replaced', completed_at = now(), updated_at = now()
   where business_id = e.business_id and entity_ref = e.id and kind = 'waitlist_offer' and status = 'pending';
  insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref) values (e.business_id, e.customer_id, 'waitlist_offer', 'sms', v_due, 1, e.id);
  return jsonb_build_object('offered_start', v_slot.slot_start, 'expires_at', v_until, 'sends_at', v_due);
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 7. Execute rights (SEC-6, SEC-7), and the result is exactly this file's
do $$ declare r record; begin
  for r in select m.sig, m.want, p.proname::text name from pg_temp.mine() m join pg_proc p on p.oid = to_regprocedure(m.sig) loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', r.sig);
    if r.name = any (array['zella_calendar_range', 'zella_calendar_days', 'zella_calendar_openings', 'zella_calendar_waiting', 'zella_waitlist_offer']) then execute format('grant execute on function %s to authenticated', r.sig); end if;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then raise exception 'VERSION_MISMATCH: % is not this file''s version (%)', r.sig, md5(pg_get_functiondef(to_regprocedure(r.sig))); end if;
  end loop;
end $$;
commit;
