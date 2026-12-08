-- Undoes sql/zella_overnight_hours.sql: puts back zella_available_slots, zella_business_open and
-- zella_save_business_hours exactly as they were, drops zella_open_ranges, zella_wall_instants and the check
-- business_hours_not_empty, and puts back business_hours_check (closes > opens). Refuses (ROLLBACK_BLOCKED) while any business has hours past
-- midnight stored, since the old check can't hold them and no row is deleted (DB-4): the owner changes those hours
-- first. Refuses (ROLLBACK_DRIFT) when a function has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_hours carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
begin
  if exists (select 1 from public.business_hours where closes <= opens) then
    raise exception 'ROLLBACK_BLOCKED: % opening hours run past midnight; change them before rolling back', (select count(*) from public.business_hours where closes <= opens);
  end if;
end $$;
do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)": "54aa3481f964a58a50013767778bb2c7",
    "public.zella_business_open(uuid,timestamp with time zone)": "de75f600847bcbe2dff5f2574619f50e",
    "public.zella_save_business_hours(uuid,jsonb)": "63f9a7910e57a68f24add0aff2546963"
}';
  added constant jsonb := '{
    "public.zella_wall_instants(tsrange,text)": "14d43f26b5fda7ec23aef8e7835f62c6",
    "public.zella_open_ranges(uuid,date,date)": "de1e8f3aa98839471809f4d793424d15"
}';
begin
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced ->> s then n_after := n_after + 1;
    elsif v = (select r.before from (values ('public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)', '5848fbf4024b7da8a49950aab849dcee'), ('public.zella_business_open(uuid,timestamp with time zone)', '315f4d58428610d47172b1492feb9954'), ('public.zella_save_business_hours(uuid,jsonb)', 'b97c330a3ab6985e5b0107ead23eca3b')) r(sig, before) where r.sig = s) then n_before := n_before + 1;
    else raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state is accepted: this migration applied (every function its own, every helper there), or already
  -- rolled back (every function the earlier one, no helper left); anything in between is refused before any change
  if n_after > 0 and n_before > 0 then
    raise exception 'ROLLBACK_DRIFT: some functions are this migration''s and some are the earlier versions';
  end if;
  if n_before = 3 and n_added > 0 and 3 > 0 then
    raise exception 'ROLLBACK_DRIFT: a helper of this migration is installed but its functions are the earlier versions';
  end if;
  if n_after = 3 and n_added < 2 and 3 > 0 then
    raise exception 'ROLLBACK_DRIFT: this migration is applied but a helper of it is missing';
  end if;
end $$;

-- ---- restored: public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)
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
   where r.lstart::date = r.lend::date
     and (
       case
         when r.hours = '{}'::jsonb and v_has_hours then  -- hours: no hours of their own, so the business's
           exists (select 1 from public.business_hours h
                    where h.business_id = p_business_id and h.weekday = extract(dow from r.lstart)::smallint
                      and r.lstart::time >= h.opens and r.lend::time <= h.closes)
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
     and not exists (   /* zella_holiday_availability: closed days, and special hours on those days */
       select 1 from public.business_closures hc
        where hc.business_id = p_business_id and r.lstart::date between hc.starts_on and hc.ends_on
          and (hc.opens is null or hc.closes is null or r.lstart::time < hc.opens or r.lend::time > hc.closes)
     )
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

-- ---- restored: public.zella_business_open(uuid,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.zella_business_open(p_business_id uuid, p_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tz text; v_local timestamp; v_day date; v_dow smallint; v_t time;
  v_clo record; v_open boolean; v_next timestamptz; d integer; v_first time;
begin
  select coalesce(timezone, 'America/New_York') into v_tz from public.businesses where id = p_business_id;
  if v_tz is null then return jsonb_build_object('open', true, 'reason', 'no_hours_set'); end if;
  v_local := p_at at time zone v_tz; v_day := v_local::date; v_dow := extract(dow from v_local)::smallint; v_t := v_local::time;

  select * into v_clo from public.business_closures c
   where c.business_id = p_business_id and v_day between c.starts_on and c.ends_on order by (c.opens is null) desc limit 1;
  if found then
    v_open := v_clo.opens is not null and v_t >= v_clo.opens and v_t < v_clo.closes;
    if v_open then return jsonb_build_object('open', true, 'reason', 'open', 'label', v_clo.label); end if;
    v_next := null;
    for d in 1..60 loop
      if exists (select 1 from public.business_closures c where c.business_id = p_business_id and (v_day + d) between c.starts_on and c.ends_on and c.opens is null) then continue; end if;
      select min(h.opens) into v_first from public.business_hours h where h.business_id = p_business_id and h.weekday = extract(dow from (v_day + d))::smallint;
      if v_first is not null then v_next := ((v_day + d) + v_first) at time zone v_tz; exit; end if;
    end loop;
    return jsonb_build_object('open', false, 'reason', 'holiday', 'label', v_clo.label, 'next_open', v_next);
  end if;

  if not exists (select 1 from public.business_hours h where h.business_id = p_business_id) then
    return jsonb_build_object('open', true, 'reason', 'no_hours_set');
  end if;
  if exists (select 1 from public.business_hours h where h.business_id = p_business_id and h.weekday = v_dow and v_t >= h.opens and v_t < h.closes) then
    return jsonb_build_object('open', true, 'reason', 'open');
  end if;

  select min(h.opens) into v_first from public.business_hours h where h.business_id = p_business_id and h.weekday = v_dow and h.opens > v_t;
  if v_first is not null then
    v_next := (v_day + v_first) at time zone v_tz;
  else
    for d in 1..60 loop
      if exists (select 1 from public.business_closures c where c.business_id = p_business_id and (v_day + d) between c.starts_on and c.ends_on and c.opens is null) then continue; end if;
      select min(h.opens) into v_first from public.business_hours h where h.business_id = p_business_id and h.weekday = extract(dow from (v_day + d))::smallint;
      if v_first is not null then v_next := ((v_day + d) + v_first) at time zone v_tz; exit; end if;
    end loop;
  end if;
  return jsonb_build_object('open', false, 'reason', 'closed_hours', 'next_open', v_next);
end $function$;

-- ---- restored: public.zella_save_business_hours(uuid,jsonb)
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
    if v_close <= v_open then raise exception 'CLOSES_BEFORE_OPENS'; end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(p_hours) with ordinality a(v, i), jsonb_array_elements(p_hours) with ordinality b(v, i)
              where a.i < b.i and (a.v ->> 'weekday')::int = (b.v ->> 'weekday')::int
                and (a.v ->> 'opens')::time < (b.v ->> 'closes')::time and (b.v ->> 'opens')::time < (a.v ->> 'closes')::time) then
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

drop function if exists public.zella_open_ranges(uuid, date, date);
drop function if exists public.zella_wall_instants(tsrange, text);
alter table public.business_hours drop constraint if exists business_hours_not_empty;
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_hours'::regclass and conname = 'business_hours_check') then
    alter table public.business_hours add constraint business_hours_check check (closes > opens);
  end if;
end $$;

commit;
