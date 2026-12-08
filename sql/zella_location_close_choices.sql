-- Zella Voice: closing a location with choices (LO13 flow, design "Close" steps 2 and 4; COM-5, COM-6, COM-7, NN-3).
-- Before zella_location_close can run, the business chooses what happens to the location's future bookings and open
-- callbacks. Nothing is cancelled for it; nothing is sent directly.
-- Purpose:
--   1. zella_location_close_preview(location, target): every future booking at the location, and whether it fits at the
--      target location of the same business: the target is active (not paused, closed or setting up), open at the start
--      and the end of the booking on its own clock (zella_location_open_at), the booking's rooms or chairs are not at
--      another location, and its staff member works at the target (staff_locations). Each clash says why. Also the open
--      callbacks to move. Read by the business's owner and admins, and platform admins with businesses.view.
--   2. zella_location_close_move(location, target, cancel_clashes, reason, clashes): the business's owner only, or a
--      platform admin with businesses.manage and a reason (LO9). Moves every booking that fits to the target; cancels the
--      clashes only when cancel_clashes is true and clashes lists exactly the bookings that clash now, under the locks
--      (the ones the preview showed); any difference cancels nothing (CLASHES_CHANGED: preview again). Otherwise they
--      stay and are listed, and the close stays refused. Moves every open callback. Customers hear through the existing path as queued work, never directly:
--        moved: a queued record_status_update ("<business>: your appointment on <when> is now at <location>, <address>.")
--        cancelled: the existing cancellation_confirmation the booking trigger queues.
--      In a regulated industry (zella_business_regulated, COM-5) nothing is queued: each message becomes a draft in
--      message_drafts that a person approves (zella_decide_draft), and the cancellation the trigger queued is cancelled
--      (outcome draft_instead) before anything can send. Recorded in location_close_moves and audited.
-- Dependencies: sql/zella_location_screens.sql, sql/zella_location_pilot.sql (zella_business_regulated),
-- sql/zella_location_time_zone.sql; zella_queue_customer_message, message_drafts, followup_tasks (live).
-- Version guard (DB-3): every function here must be absent or exactly this file's. Safe to run twice.
-- Verify: tests/location_close_choices/run.sh. Rollback: sql/rollback/zella_location_close_choices_rollback.sql.
-- Needs the owner's approval before production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_location_fit(uuid,uuid)": "ea4f71644065f22fcafc30d1788e8578",
    "public.zella_location_close_preview(uuid,uuid)": "6c180fc189a2e74e63955e45bc99480e",
    "public.zella_location_close_move(uuid,uuid,boolean,text,uuid[])": "c22d3ac0c072df193f865ddc2be33968"
  }';
begin
  if to_regprocedure('public.zella_location_open_at(uuid,timestamptz)') is null or to_regprocedure('public.zella_business_regulated(uuid)') is null
     or to_regprocedure('public.zella_appointment_time_zone(uuid)') is null or to_regprocedure('public.zella_queue_customer_message(uuid,uuid,text,jsonb,interval,uuid,interval)') is null
     or to_regclass('public.message_drafts') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_screens.sql, sql/zella_location_pilot.sql and sql/zella_location_time_zone.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create table if not exists public.location_close_moves (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  location_id uuid not null,
  target_location_id uuid not null,
  moved integer not null,
  cancelled integer not null,
  left_in_place integer not null,
  callbacks_moved integer not null,
  messages_queued integer not null,
  drafts integer not null,
  reason text check (reason is null or length(reason) <= 300),
  done_by uuid not null,
  created_at timestamptz not null default now(),
  constraint location_close_moves_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id),
  constraint location_close_moves_target_fkey foreign key (business_id, target_location_id) references public.locations (business_id, id)
);
comment on table public.location_close_moves is 'Zella Voice what a closing location''s bookings and callbacks became (sql/zella_location_close_choices.sql)';
create index if not exists location_close_moves_location_idx on public.location_close_moves (business_id, location_id, created_at desc);
alter table public.location_close_moves enable row level security;
revoke all on table public.location_close_moves from public, anon, authenticated;

-- null when the booking fits at the target, else the reason (server helper)
create or replace function public.zella_location_fit(p_appointment uuid, p_target uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare a public.appointments; t public.locations; o jsonb; v_at timestamptz; v_close timestamptz; v_tz text; i integer := 0;
begin
  select * into a from public.appointments where id = p_appointment;
  select * into t from public.locations where id = p_target;
  if a.id is null or t.id is null or t.business_id <> a.business_id then return 'target_not_in_business'; end if;
  if t.status <> 'active' then return 'target_not_open'; end if;
  -- open from the start to the end with no gap: walk from each opening's close to the next, so back-to-back periods
  -- (09:00 to 12:00, 12:00 to 17:00) join; a close time the fall-back hour makes ambiguous is the first one after now
  v_at := a.start_time;
  loop
    o := public.zella_location_open_at(t.id, v_at);
    if not coalesce((o ->> 'open')::boolean, false) then return 'target_closed_then'; end if;
    v_tz := o ->> 'time_zone';
    if o ->> 'reason' = 'no_hours_set' then
      -- no hours set: open all day, until the next local midnight; a booking that runs past it is checked again there
      -- (a closed day after it still refuses the move); one that ends at midnight fits
      v_close := (date_trunc('day', v_at at time zone v_tz) + interval '1 day') at time zone v_tz;
    else
      v_close := (o ->> 'closes_at')::timestamptz;
    end if;
    if v_close is null then return 'target_closed_then'; end if;
    if o ->> 'reason' = 'no_hours_set' then null;
    elsif v_close - interval '1 hour' > v_at and (v_close - interval '1 hour') at time zone v_tz = v_close at time zone v_tz then
      v_close := v_close - interval '1 hour';   -- the same wall time an hour earlier: the first occurrence
    elsif v_close <= v_at and (v_close + interval '1 hour') at time zone v_tz = v_close at time zone v_tz then
      v_close := v_close + interval '1 hour';
    end if;
    if v_close <= v_at then return 'target_closed_then'; end if;
    exit when v_close >= a.end_time;
    v_at := v_close; i := i + 1;
    if i > 48 then return 'target_closed_then'; end if;
  end loop;
  if exists (select 1 from public.resources r where r.id = any (coalesce(a.resource_ids, '{}')) and r.location_id is not null and r.location_id <> t.id) then
    return 'resource_at_another_location';
  end if;
  -- the lead and every crew member: someone linked to chosen locations must be linked to the target
  if exists (select 1 from (select a.staff_id as s union select unnest(coalesce(a.crew_staff_ids, '{}'))) p
              where p.s is not null and exists (select 1 from public.staff_locations x where x.staff_id = p.s)
                and not exists (select 1 from public.staff_locations x where x.staff_id = p.s and x.location_id = t.id)) then
    return 'staff_not_at_target';
  end if;
  return null;
end $$;
revoke all on function public.zella_location_fit(uuid, uuid) from public, anon, authenticated;

create or replace function public.zella_location_close_preview(p_location uuid, p_target uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.locations; t public.locations;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.view', null);
  select * into t from public.locations where id = p_target and business_id = l.business_id;
  if t.id is null or t.id = l.id then raise exception 'LOCATION_NOT_IN_BUSINESS'; end if;
  -- complete: false when more than 500 bookings wait; the move then refuses to cancel any (it can't have been shown)
  return jsonb_build_object('location_id', l.id, 'target_location_id', t.id, 'regulated', public.zella_business_regulated(l.business_id),
    'total_bookings', (select count(*) from public.appointments a where a.business_id = l.business_id and a.location_id = l.id and a.end_time > now()
                         and public.zella_appointment_holds_time(a.status, a.booking_state, a.hold_expires_at)),
    'complete', (select count(*) from public.appointments a where a.business_id = l.business_id and a.location_id = l.id and a.end_time > now()
                   and public.zella_appointment_holds_time(a.status, a.booking_state, a.hold_expires_at)) <= 500,
    'open_callbacks', (select count(*) from public.callbacks c where c.business_id = l.business_id and c.location_id = l.id and c.status not in ('completed', 'cancelled')),
    'bookings', coalesce((select jsonb_agg(jsonb_build_object('appointment_id', x.id, 'start_time', x.start_time, 'end_time', x.end_time,
                            'fits', x.why is null, 'clash', x.why) order by x.start_time)
                           from (select a.id, a.start_time, a.end_time, public.zella_location_fit(a.id, t.id) as why from public.appointments a
                                  where a.business_id = l.business_id and a.location_id = l.id and a.end_time > now()
                                    and public.zella_appointment_holds_time(a.status, a.booking_state, a.hold_expires_at)
                                  order by a.start_time limit 500) x), '[]'));
end $$;
revoke all on function public.zella_location_close_preview(uuid, uuid) from public, anon;
grant execute on function public.zella_location_close_preview(uuid, uuid) to authenticated;

create or replace function public.zella_location_close_move(p_location uuid, p_target uuid, p_cancel_clashes boolean, p_reason text, p_clashes uuid[] default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; t public.locations; a jsonb; r record; v_why text; v_reg boolean; v_biz text; v_when text; v_addr text;
        v_moved integer := 0; v_cancel integer := 0; v_left integer := 0; v_cb integer; v_q integer := 0; v_d integer := 0; v_reason text; v_id uuid;
        v_only integer; v_staff integer := 0; v_now uuid[]; v_cut timestamptz;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner'], 'businesses.manage', p_reason);   -- LO9: the owner closes
  v_reason := public.zella_admin_reason(p_reason);
  if p_cancel_clashes is null then raise exception 'DECISION_REQUIRED'; end if;
  perform 1 from public.businesses where id = l.business_id for update;
  select * into l from public.locations where id = l.id for update;   -- read again under the lock: a main change or close may have committed meanwhile
  perform public.zella_booking_lock(l.business_id);
  select * into t from public.locations where id = p_target and business_id = l.business_id;
  if t.id is null or t.id = l.id then raise exception 'LOCATION_NOT_IN_BUSINESS'; end if;
  if l.status = 'closed' then raise exception 'LOCATION_CLOSED'; end if;
  if l.is_main then raise exception 'MAIN_LOCATION' using hint = 'Choose another main location first.'; end if;   -- nothing moves away from main
  if t.status <> 'active' then raise exception 'TARGET_NOT_OPEN'; end if;   -- before any booking or callback moves
  v_cut := clock_timestamp();   -- one moment after the locks, for the clash check and the moves alike
  if p_cancel_clashes and (select count(*) from public.appointments ap where ap.business_id = l.business_id and ap.location_id = l.id
                             and ap.end_time > v_cut and public.zella_appointment_holds_time(ap.status, ap.booking_state, ap.hold_expires_at)) > 500 then
    raise exception 'TOO_MANY_TO_PREVIEW' using hint = 'Move the bookings that fit first, then preview again before cancelling.';
  end if;
  if p_cancel_clashes then   -- only the clashes the admin saw: the set now, under the locks, must be exactly the one sent
    select coalesce(array_agg(x.id order by x.id), '{}') into v_now
      from (select ap.id from public.appointments ap
             where ap.business_id = l.business_id and ap.location_id = l.id and ap.end_time > v_cut
               and public.zella_appointment_holds_time(ap.status, ap.booking_state, ap.hold_expires_at) for update) x
     where public.zella_location_fit(x.id, t.id) is not null;
    if p_clashes is null or v_now is distinct from (select coalesce(array_agg(distinct c order by c), '{}') from unnest(p_clashes) c where c is not null) then
      raise exception 'CLASHES_CHANGED' using hint = 'The bookings that can''t move changed. Preview again; nothing was moved or canceled.';
    end if;
  end if;
  v_reg := public.zella_business_regulated(l.business_id);
  select b.name into v_biz from public.businesses b where b.id = l.business_id;
  v_addr := nullif(public.zella_location_effective(t.id, 'address') ->> 'line1', '');
  for r in select ap.* from public.appointments ap
            where ap.business_id = l.business_id and ap.location_id = l.id and ap.end_time > v_cut   -- after the locks, not the call's start
              and public.zella_appointment_holds_time(ap.status, ap.booking_state, ap.hold_expires_at)
            order by ap.start_time for update loop
    v_why := public.zella_location_fit(r.id, t.id);
    if v_why is null then
      update public.appointments set location_id = t.id, updated_at = now() where id = r.id;
      v_moved := v_moved + 1;
      if r.customer_id is not null then
        v_when := to_char(r.start_time at time zone coalesce(public.zella_appointment_time_zone(r.id), 'America/New_York'), 'Dy Mon FMDD "at" FMHH12:MI AM');
        if v_reg then
          insert into public.message_drafts (business_id, customer_id, body, reason, entity_id)
          values (l.business_id, r.customer_id, left('Your appointment on ' || v_when || ' is now at ' || t.name || coalesce(', ' || v_addr, '') || '.', 300), 'Location closing', r.id);
          v_d := v_d + 1;
        else
          v_id := public.zella_queue_customer_message(l.business_id, r.customer_id, 'record_status_update',
            jsonb_build_object('status_line', left(v_biz || ': your appointment on ' || v_when || ' is now at ' || t.name || coalesce(', ' || v_addr, '') || '.', 300),
                               'status', 'moved', 'record_title', ''), interval '1 minute', r.id, interval '0');
          if v_id is not null then v_q := v_q + 1; end if;
        end if;
      end if;
    elsif p_cancel_clashes and r.id = any (v_now) then
      -- only a clash the owner approved (the set checked above); one that clashes only now (the target's hours changed
      -- meanwhile) is left in place and counted, never cancelled
      update public.appointments set status = 'cancelled', cancelled_at = now(), cancel_reason = left('Location closed: ' || v_reason, 300), updated_at = now() where id = r.id;
      v_cancel := v_cancel + 1;
      if r.customer_id is not null then
        if v_reg then   -- COM-5: the cancellation the booking trigger queued becomes a draft a person approves
          update public.followup_tasks set status = 'cancelled', outcome = 'draft_instead', updated_at = now()
           where appointment_id = r.id and kind = 'cancellation_confirmation' and status = 'pending';
          v_when := to_char(r.start_time at time zone coalesce(public.zella_appointment_time_zone(r.id), 'America/New_York'), 'Dy Mon FMDD "at" FMHH12:MI AM');
          insert into public.message_drafts (business_id, customer_id, body, reason, entity_id)
          values (l.business_id, r.customer_id, left('Your appointment on ' || v_when || ' has been cancelled. Please call us to book again.', 300), 'Location closing', r.id);
          v_d := v_d + 1;
        elsif exists (select 1 from public.followup_tasks f where f.appointment_id = r.id and f.kind = 'cancellation_confirmation' and f.status = 'pending') then
          v_q := v_q + 1;
        end if;
      end if;
    else
      v_left := v_left + 1;
    end if;
  end loop;
  update public.callbacks set location_id = t.id, updated_at = now()
   where business_id = l.business_id and location_id = l.id and status not in ('completed', 'cancelled');
  get diagnostics v_cb = row_count;
  if v_d > 0 then
    perform public.zella_notify_owners(l.business_id, 'draft_ready', 'Messages are ready to review', 'Check them and send them, or dismiss them.', 'info', 'drafts');
  end if;
  insert into public.location_close_moves (business_id, location_id, target_location_id, moved, cancelled, left_in_place, callbacks_moved, messages_queued, drafts, reason, done_by)
  values (l.business_id, l.id, t.id, v_moved, v_cancel, v_left, v_cb, v_q, v_d, v_reason, auth.uid());
  perform public.zella_actor_audit(auth.uid(), 'location.close_prepared', 'location', l.id, l.business_id, null,
    jsonb_build_object('location_id', l.id, 'target', t.id, 'moved', v_moved, 'cancelled', v_cancel, 'left', v_left, 'callbacks_moved', v_cb,
                       'messages_queued', v_q, 'drafts', v_d, 'by', a ->> 'kind', 'reason', v_reason));
  -- people who work only here block the close too (the same check as zella_location_close, MEMBERS_ONLY_HERE)
  select count(distinct x.member_id) into v_only from public.member_locations x where x.location_id = l.id
     and not exists (select 1 from public.member_locations y join public.locations o on o.id = y.location_id
                      where y.member_id = x.member_id and y.location_id <> l.id and o.status <> 'closed');
  -- staff linked only here block it too (zella_location_close, STAFF_ONLY_HERE)
  select count(distinct x.staff_id) into v_staff from public.staff_locations x join public.staff_members s on s.id = x.staff_id and s.business_id = x.business_id
   where x.business_id = l.business_id and x.location_id = l.id and s.is_active
     and not exists (select 1 from public.staff_locations y join public.locations o on o.id = y.location_id
                      where y.staff_id = x.staff_id and y.location_id <> l.id and o.status <> 'closed');
  return jsonb_build_object('moved', v_moved, 'cancelled', v_cancel, 'left', v_left, 'callbacks_moved', v_cb, 'messages_queued', v_q, 'drafts', v_d,
                            'members_only_here', v_only, 'staff_only_here', v_staff, 'ready_to_close', v_left = 0 and v_only = 0 and v_staff = 0);
end $$;
revoke all on function public.zella_location_close_move(uuid, uuid, boolean, text, uuid[]) from public, anon;
grant execute on function public.zella_location_close_move(uuid, uuid, boolean, text, uuid[]) to authenticated;

commit;
