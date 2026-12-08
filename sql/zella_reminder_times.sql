-- Zella Voice: appointment reminders at the times each business chooses, inside 07:00-21:00 in the recipient's local
-- time, correct in every US time zone and across daylight-saving changes (owner decisions 1 Dec 2026, replacing the
-- fixed schedule of COM-15 while keeping its safe limits; COM-3, DB-10, ARC-5, ARC-6, ARC-7).
-- Before this file (production, 1 Dec 2026): the business's hours_before were honored, but a reminder could be due at
-- any hour of the night (no 07:00-21:00 window at all), "1 day before" was 24 real hours (an hour off by the clock
-- across a daylight-saving change), the fallback was a flat 24 hours (not the industry's default, not COM-15), and
-- nothing in the database checked the chosen times (docs/admin/TIMEZONE_AUDIT.md).
--
--   zella_reminder_plan(p_start, p_now, p_offsets, p_business_tz, p_recipient_tz) -> (hours_before, due_at, moved):
--     the one place reminder times are worked out (ARC-7). For each offset, largest first:
--       - whole days (24, 48, ... hours) keep the visit's wall-clock time in the business's zone ("1 day before 10:00"
--         is 10:00 the day before, 23 or 25 real hours across a daylight-saving change); other offsets are real hours;
--       - outside 07:00-21:00 in the recipient's zone it moves EARLIER, to 20:00 (the same evening, or the evening
--         before when it fell before 07:00); never later, never past the visit (zella_reminder_window);
--       - if that is not after p_now, it is dropped (REQ-MSG-30: the confirmation stands);
--       - two offsets landing on the same time make one reminder (never a duplicate).
--     p_offsets null = the platform default, REQ-MSG-30 (today's COM-15 schedule) by notice in the business's zone:
--     more than 48 h ahead 24 h and 2 h; under 1 h none; same day 1 h; otherwise 2 h (1 h if 2 h is already past).
--   zella_reminder_offsets(p_business_id, p_config): the offsets in force (ARC-6): the business's hours_before when its
--     reminder automation has one (an empty list = the business chose none), else its industry's
--     (industry_configurations.automation_defaults.appointment_reminder.settings.hours_before) when valid, else null
--     (the platform default).
--   zella_reminder_offsets_valid(jsonb): the check on chosen times: a list of at most 3 distinct numbers, each from
--     0.25 (15 minutes) to 168 (7 days) hours in 15 minute steps. Enforced on automations by the trigger
--     zella_reminder_hours_check (BAD_FIELD:hours_before, the code zella_clean_automation_config already uses), only
--     when the times change: an older automation with more than 3 times can still be paused or edited otherwise.
--   zella_reminder_window(p_at, p_tz, p_move): p_at when inside 07:00-21:00 in p_tz; else 'earlier' = 20:00 before it,
--     'later' = the next 07:00.
--   zella_schedule_reminders(p_appointment_id, p_config, p_reason): queues the plan for one appointment;
--   zella_replan_reminders(p_appointment_id, p_reason): cancels its waiting reminders and queues them again.
--   zella_reminder_timezone_trg: a customer's or a business's time zone changes: their upcoming reminders are re-planned
--     (triggers zella_customer_timezone_replan, zella_business_timezone_replan).
-- Replaced (each must be exactly production's version of 1 Dec 2026 or this file's, else VERSION_MISMATCH, DB-3):
--   zella_replace_reminders  same, its reminder loop now zella_schedule_reminders (the booking confirmation unchanged);
--   zella_resync_reminders   same, through zella_replan_reminders;
--   zella_claim_reminders    one more final check (ARC-4, COM-3): a reminder claimed outside 07:00-21:00 in the
--                            recipient's zone (the worker was late) waits for the next 07:00 when that is still before
--                            the visit, else it is skipped with error outside_contact_hours; it is never sent at night.
--                            The payload to n8n is unchanged.
-- Who: every function is server only (security definer called from triggers and the scheduler; none callable by
-- signed-in or signed-out callers, SEC-7). Nothing reads another business's rows: each works from one appointment and
-- its own business and customer (TEN-3).
-- Data (owner decision T4, 1 Dec 2026): the reminders already waiting are recalculated when this file is applied (the
-- last block): those of an upcoming confirmed appointment whose waiting reminders differ from the new plan are canceled
-- ('reminder_times_applied') and queued again; nothing is deleted, nothing else is rewritten (DB-5); a second run
-- finds nothing to change.
-- Needs sql/zella_customer_timezone.sql (zella_recipient_timezone). Safe to run twice (DB-2).
-- At most 3 times (owner decision T1): the setup wizard, the automations screen and owner-provision-business cap at 3
-- on this branch (web/src/automationOptions.js, owner-provision-business/reminder_times.ts); deploy them first.
-- Verify: select * from public.zella_reminder_plan(timestamptz '2027-03-14 14:00Z', timestamptz '2027-03-01 14:00Z',
--   '{24}', 'America/New_York', null);  -> 24, 2027-03-13 15:00 UTC (10:00 EST), not moved.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_reminder_times_rollback.sql.
-- Tests: tests/timezones/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- automations, businesses and customers carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text;
  replaced constant jsonb := '{
    "public.zella_replace_reminders(uuid,boolean,text)": ["9d4000caaf70cc4a31fb48466dfaef62", "162d666a2d839fdda4aa148a6f81e944"],
    "public.zella_resync_reminders(uuid)": ["117510bdf1d0f1ab99d23bd472f8433a", "2d76ef48ca5600dcb0534b457a74bf08"],
    "public.zella_claim_reminders(integer,text)": ["dc0b1d2db6e560936555f28172dabab7", "cbe05693c4237422400b37b7abe4dff2"]
  }';
  added constant jsonb := '{
    "public.zella_reminder_window(timestamp with time zone,text,text)": "0cdffad40c03101a93e2dc12827c718f",
    "public.zella_reminder_offsets_valid(jsonb)": "0abc119c54fb0b41f524b1e50c1fa15a",
    "public.zella_reminder_plan(timestamp with time zone,timestamp with time zone,numeric[],text,text)": "e0eec9bdb4461fac32b7ddc8772fa966",
    "public.zella_reminder_offsets(uuid,jsonb)": "c429f01f77d125afa9226c64a7b109f0",
    "public.zella_schedule_reminders(uuid,jsonb,text)": "e4e668e44e1997f202be4e6ac86ed923",
    "public.zella_replan_reminders(uuid,text)": "66752115e3d78fe30a433443471a6a0c",
    "public.zella_reminder_hours_trg()": "79c8f57137be0f8cf1411285fe08f738",
    "public.zella_reminder_timezone_trg()": "738af9bdb548e68b7230b12faf2e7e16"
  }';
begin
  if to_regprocedure('public.zella_recipient_timezone(uuid,uuid)') is null then
    raise exception 'VERSION_MISMATCH: zella_recipient_timezone is missing (apply sql/zella_customer_timezone.sql first)';
  end if;
  if to_regprocedure('public.zella_channel_supported(text,text)') is null or to_regprocedure('public.zella_channel_on_hold(uuid,text)') is null
     or to_regprocedure('public.zella_confirmation_code_line(uuid)') is null or to_regprocedure('public.zella_reschedule_line(uuid)') is null then
    raise exception 'VERSION_MISMATCH: a function the reminder sender uses is missing';
  end if;
  if to_regclass('public.industry_configurations') is null or to_regclass('public.appointment_reminders') is null then
    raise exception 'VERSION_MISMATCH: industry_configurations or appointment_reminders is missing';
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

-- ---- the window: 07:00-21:00 in one zone
create or replace function public.zella_reminder_window(p_at timestamptz, p_tz text, p_move text) returns timestamptz
language plpgsql stable set search_path = public as $$
declare v_local timestamp := p_at at time zone p_tz; v_t time := (p_at at time zone p_tz)::time;
begin
  if v_t >= time '07:00' and v_t < time '21:00' then return p_at; end if;
  if p_move = 'earlier' then   -- 20:00 the same evening, or the evening before when it fell before 07:00
    return ((v_local::date - case when v_t < time '07:00' then 1 else 0 end) + time '20:00') at time zone p_tz;
  end if;
  return ((v_local::date + case when v_t >= time '21:00' then 1 else 0 end) + time '07:00') at time zone p_tz;   -- the next 07:00
end $$;

-- ---- the check on chosen times
create or replace function public.zella_reminder_offsets_valid(p jsonb) returns boolean
language plpgsql immutable set search_path = public as $$
declare e jsonb; v numeric; seen numeric[] := '{}';
begin
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) > 3 then return false; end if;
  for e in select x from jsonb_array_elements(p) x loop
    if jsonb_typeof(e) <> 'number' then return false; end if;
    v := (e #>> '{}')::numeric;
    if v < 0.25 or v > 168 or (v * 4) <> trunc(v * 4) or v = any (seen) then return false; end if;
    seen := seen || v;
  end loop;
  return true;
end $$;

-- ---- the plan
create or replace function public.zella_reminder_plan(p_start timestamptz, p_now timestamptz, p_offsets numeric[], p_business_tz text, p_recipient_tz text)
returns table (hours_before numeric, due_at timestamptz, moved boolean)
language plpgsql stable set search_path = public as $$
declare v_btz text := coalesce(nullif(trim(p_business_tz), ''), 'America/New_York'); v_rtz text := nullif(trim(p_recipient_tz), '');
        v_offsets numeric[] := p_offsets; h numeric; v_due timestamptz; v_at timestamptz; v_taken timestamptz[] := '{}';
begin
  begin perform p_now at time zone v_btz; exception when others then v_btz := 'America/New_York'; end;
  v_rtz := coalesce(v_rtz, v_btz);
  begin perform p_now at time zone v_rtz; exception when others then v_rtz := v_btz; end;
  if p_start is null or p_now is null or p_start <= p_now then return; end if;
  if v_offsets is null then   -- platform default: REQ-MSG-30 (COM-15 before 1 Dec 2026), by notice in the business's zone
    v_offsets := case
      when p_start - p_now > interval '48 hours' then array[24, 2]::numeric[]
      when p_start - p_now < interval '1 hour' then array[]::numeric[]
      when (p_start at time zone v_btz)::date = (p_now at time zone v_btz)::date then array[1]::numeric[]
      when p_start - interval '2 hours' > p_now then array[2]::numeric[]
      else array[1]::numeric[] end;
  end if;
  for h in select distinct x from unnest(v_offsets) x where x > 0 order by 1 desc loop
    if h % 24 = 0 then   -- whole days keep the visit's wall-clock time in the business's zone
      v_at := ((p_start at time zone v_btz) - make_interval(days => (h / 24)::integer)) at time zone v_btz;
    else
      v_at := p_start - make_interval(secs => h * 3600);
    end if;
    v_due := public.zella_reminder_window(v_at, v_rtz, 'earlier');
    if v_due <= p_now or v_due >= p_start or v_due = any (v_taken) then continue; end if;
    v_taken := v_taken || v_due;
    hours_before := h; due_at := v_due; moved := v_due <> v_at;
    return next;
  end loop;
end $$;

-- ---- which offsets: business, then industry, then platform (null)
create or replace function public.zella_reminder_offsets(p_business_id uuid, p_config jsonb) returns numeric[]
language plpgsql stable set search_path = public as $$
declare v jsonb;
begin
  if jsonb_typeof(p_config -> 'hours_before') = 'array' then
    return array(select (e #>> '{}')::numeric from jsonb_array_elements(p_config -> 'hours_before') e
                  where jsonb_typeof(e) = 'number' and (e #>> '{}')::numeric > 0 and (e #>> '{}')::numeric <= 168);
  end if;
  select ic.automation_defaults #> '{appointment_reminder,settings,hours_before}' into v
    from public.industry_configurations ic join public.businesses b on b.industry_id = ic.industry_id
   where b.id = p_business_id order by ic.updated_at desc limit 1;
  if public.zella_reminder_offsets_valid(v) then
    return array(select (e #>> '{}')::numeric from jsonb_array_elements(v) e);
  end if;
  return null;
end $$;

-- ---- queue one appointment's reminders
create or replace function public.zella_schedule_reminders(p_appointment_id uuid, p_config jsonb, p_reason text) returns integer
language plpgsql security definer set search_path = public as $$
declare a record; v_btz text; v_rtz text; p record; n integer := 0; k integer;
        v_channel text := case when coalesce(p_config ->> 'channel', 'sms') = 'email' then 'email' else 'sms' end;
begin
  select * into a from public.appointments where id = p_appointment_id;
  if not found or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or a.start_time <= now() then return 0; end if;
  select b.timezone into v_btz from public.businesses b where b.id = a.business_id;
  v_rtz := public.zella_recipient_timezone(a.customer_id, a.business_id);
  for p in select * from public.zella_reminder_plan(a.start_time, now(), public.zella_reminder_offsets(a.business_id, p_config), v_btz, v_rtz) loop
    insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel)
    values (a.business_id, a.id, a.customer_id, 'reminder', p.hours_before, p_reason, p.due_at, v_channel) on conflict do nothing;
    get diagnostics k = row_count; n := n + k;
  end loop;
  return n;
end $$;

-- ---- cancel and queue again (settings or a time zone changed)
create or replace function public.zella_replan_reminders(p_appointment_id uuid, p_reason text) returns integer
language plpgsql security definer set search_path = public as $$
declare a record; v_rem record;
begin
  update public.appointment_reminders set status = 'cancelled', error = p_reason
   where appointment_id = p_appointment_id and kind = 'reminder' and status = 'pending';
  select business_id into a from public.appointments where id = p_appointment_id;
  if not found then return 0; end if;
  select x.* into v_rem from public.automations x where x.business_id = a.business_id and x.trigger_type = 'appointment_reminder' and x.status = 'active' limit 1;
  if v_rem.id is null or not public.zella_channel_supported('appointment_reminder', v_rem.trigger_config ->> 'channel') then return 0; end if;
  return public.zella_schedule_reminders(p_appointment_id, v_rem.trigger_config, p_reason);
end $$;

-- ---- replaced: the booking path (only the reminder loop changed)
create or replace function public.zella_replace_reminders(p_appointment_id uuid, p_send_confirmation boolean default false, p_reason text default 'booked')
returns void language plpgsql security definer set search_path = public as $$
declare a record; v_rem record; v_conf record;
begin
  update public.appointment_reminders set status = 'cancelled', error = 'replaced' where appointment_id = p_appointment_id and status in ('pending');
  select * into a from public.appointments where id = p_appointment_id;
  if not found or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or a.start_time <= now() then return; end if;

  select x.* into v_rem from public.automations x where x.business_id = a.business_id and x.trigger_type = 'appointment_reminder' and x.status = 'active' limit 1;
  if v_rem.id is not null and public.zella_channel_supported('appointment_reminder', v_rem.trigger_config ->> 'channel') then /* zella_channel_review */
    perform public.zella_schedule_reminders(a.id, v_rem.trigger_config, p_reason);   /* zella_reminder_times: business > industry > platform, 07:00-21:00 */
  end if;
  -- the booking message. No "please confirm" message follows it: the customer only ever has the Reschedule button.
  select x.* into v_conf from public.automations x where x.business_id = a.business_id and x.trigger_type = 'appointment_confirmation' and x.status = 'active' limit 1;
  if v_conf.id is not null and p_send_confirmation and public.zella_channel_supported('appointment_confirmation', v_conf.trigger_config ->> 'channel') then
    insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, reason, due_at, channel)
    values (a.business_id, a.id, a.customer_id, 'confirmation', p_reason, now(), (case when coalesce(v_conf.trigger_config ->> 'channel', 'sms') = 'email' then 'email' else 'sms' end) /* zella_message_settings_fix */) on conflict do nothing;
  end if;
end $$;

-- ---- replaced: the reminder automation changed
create or replace function public.zella_resync_reminders(p_business_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare a record; n integer := 0;
begin
  for a in select id from appointments where business_id = p_business_id and start_time > now() and status in ('scheduled', 'confirmed')
             and coalesce(booking_state, 'confirmed') = 'confirmed' loop
    perform public.zella_replan_reminders(a.id, 'settings_changed');   /* zella_reminder_times */
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---- replaced: the sender's claim, with the contact-hours check at the moment of sending
create or replace function public.zella_claim_reminders(p_limit integer default 25, p_channel text default 'sms') returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_res jsonb := '[]'::jsonb; r record; a record; c record; b record; v_staff text;
        v_channel text := case when p_channel = 'email' then 'email' else 'sms' end;
        v_phone_ok boolean; v_email_ok boolean; v_rtz text; v_next timestamptz;
begin
  for r in select * from public.appointment_reminders where status = 'pending' and due_at <= now() and channel = v_channel order by due_at
           limit greatest(1, least(coalesce(p_limit, 25), 100)) for update skip locked loop
    select * into a from public.appointments where id = r.appointment_id;
    select * into c from public.customers where id = r.customer_id;
    select id, name, coalesce(timezone, 'America/New_York') as tz, suspended_at, cancelled_at into b from public.businesses where id = r.business_id;
    if a.id is null or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or (r.kind in ('reminder', 'confirmation_request') and a.start_time <= now()) then
      update public.appointment_reminders set status = 'skipped', error = 'appointment_no_longer_active' where id = r.id; continue;
    end if;
    /* zella_reminder_times: a reminder goes only between 07:00 and 21:00 in the recipient's time (COM-3); a late one
       waits for the next 07:00 if that is still before the visit, otherwise it is skipped, never sent at night */
    if r.kind = 'reminder' then
      v_rtz := public.zella_recipient_timezone(r.customer_id, r.business_id);
      v_next := public.zella_reminder_window(now(), v_rtz, 'later');
      if v_next > now() then
        if v_next < a.start_time then
          update public.appointment_reminders set due_at = v_next where id = r.id;
        else
          update public.appointment_reminders set status = 'skipped', error = 'outside_contact_hours' where id = r.id;
        end if;
        continue;
      end if;
    end if;
    /* zella_channel_review: held while the owner chooses how it is sent */
    if public.zella_channel_on_hold(r.business_id, case when r.kind = 'reminder' then 'appointment_reminder' else 'appointment_confirmation' end) then
      update public.appointment_reminders set status = 'skipped', error = 'channel_needs_review' where id = r.id; continue;
    end if;
    /* zella_message_settings_fix: the automation that queued it must still be on */
    if not exists (select 1 from public.automations x where x.business_id = r.business_id and x.status = 'active'
                     and x.trigger_type = case when r.kind = 'reminder' then 'appointment_reminder' else 'appointment_confirmation' end) then
      update public.appointment_reminders set status = 'skipped', error = 'automation_off' where id = r.id; continue;
    end if;
    if b.suspended_at is not null or b.cancelled_at is not null or c.id is null or coalesce(c.do_not_contact, false) or (public.zella_digits(c.phone) is null and nullif(trim(coalesce(c.email, '')), '') is null) then
      update public.appointment_reminders set status = 'skipped', error = 'cannot_contact' where id = r.id; continue;
    end if;
    v_phone_ok := public.zella_digits(c.phone) is not null and not coalesce(c.do_not_sms, false);
    v_email_ok := public.zella_valid_email(c.email) and not coalesce(c.do_not_email, false);
    if v_channel = 'sms' and not v_phone_ok and v_email_ok then
      update public.appointment_reminders set channel = 'email' where id = r.id; continue;
    elsif v_channel = 'email' and not v_email_ok and v_phone_ok then
      update public.appointment_reminders set channel = 'sms' where id = r.id; continue;
    end if;
    if (v_channel = 'sms' and not v_phone_ok) or (v_channel = 'email' and not v_email_ok) then
      update public.appointment_reminders set status = 'skipped', error = 'cannot_contact' where id = r.id; continue;
    end if;
    select s.name into v_staff from public.staff_members s where s.id = a.staff_id;
    update public.appointment_reminders set status = 'sending', attempts = attempts + 1 where id = r.id;
    v_res := v_res || jsonb_build_array(jsonb_build_object('reminder_id', r.id, 'kind', r.kind, 'channel', r.channel, 'reason', r.reason, 'hours_before', r.hours_before,
      'reschedule_line', public.zella_confirmation_code_line(a.id) || public.zella_reschedule_line(a.id),   /* zella_caller_verification */
      'business', jsonb_build_object('id', b.id, 'name', b.name, 'timezone', b.tz),
      'customer', jsonb_build_object('id', c.id, 'first_name', c.first_name, 'phone', c.phone, 'email', c.email, 'preferred_contact', to_jsonb(c) ->> 'preferred_contact'),
      'appointment', jsonb_build_object('id', a.id, 'title', a.title, 'start_time', a.start_time, 'end_time', a.end_time, 'staff', v_staff)));
  end loop;
  return v_res;
end $$;

-- ---- the database check on chosen times
create or replace function public.zella_reminder_hours_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.trigger_type = 'appointment_reminder' and new.trigger_config ? 'hours_before'
     and (tg_op = 'INSERT' or old.trigger_type is distinct from new.trigger_type
          or (old.trigger_config -> 'hours_before') is distinct from (new.trigger_config -> 'hours_before'))
     and not public.zella_reminder_offsets_valid(new.trigger_config -> 'hours_before') then
    raise exception 'BAD_FIELD:hours_before';
  end if;
  return new;
end $$;
drop trigger if exists zella_reminder_hours_check on public.automations;
create trigger zella_reminder_hours_check before insert or update of trigger_config, trigger_type on public.automations
  for each row execute function public.zella_reminder_hours_trg();

-- ---- a time zone changed: re-plan that customer's, or that business's, upcoming reminders
create or replace function public.zella_reminder_timezone_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare a record; v_business uuid; v_customer uuid;
begin
  if tg_table_name = 'customers' then v_business := (to_jsonb(new) ->> 'business_id')::uuid; v_customer := new.id;
  else v_business := new.id; end if;
  for a in select x.id from public.appointments x
            where x.business_id = v_business and (v_customer is null or x.customer_id = v_customer)
              and x.start_time > now() and x.status in ('scheduled', 'confirmed') and coalesce(x.booking_state, 'confirmed') = 'confirmed' loop
    perform public.zella_replan_reminders(a.id, 'timezone_changed');
  end loop;
  return null;
end $$;
drop trigger if exists zella_customer_timezone_replan on public.customers;
create trigger zella_customer_timezone_replan after update of timezone on public.customers
  for each row when (old.timezone is distinct from new.timezone) execute function public.zella_reminder_timezone_trg();
drop trigger if exists zella_business_timezone_replan on public.businesses;
create trigger zella_business_timezone_replan after update of timezone on public.businesses
  for each row when (old.timezone is distinct from new.timezone) execute function public.zella_reminder_timezone_trg();

do $$
declare s text;
begin
  for s in select unnest(array['public.zella_reminder_window(timestamptz,text,text)', 'public.zella_reminder_offsets_valid(jsonb)',
             'public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)', 'public.zella_reminder_offsets(uuid,jsonb)',
             'public.zella_schedule_reminders(uuid,jsonb,text)', 'public.zella_replan_reminders(uuid,text)',
             'public.zella_reminder_hours_trg()', 'public.zella_reminder_timezone_trg()']) loop
    execute format('revoke all on function %s from public, anon, authenticated', s);
  end loop;
end $$;

-- ---- reminders already waiting are recalculated now (owner decision T4, 1 Dec 2026). Only an upcoming, confirmed
-- appointment of a business whose reminder automation is on, and only when its waiting reminders differ from the new
-- plan, so a second run changes nothing (DB-2). Overdue waiting reminders (due already) are left to the sender, which
-- now checks the window itself. Each replaced reminder is canceled with error 'reminder_times_applied', never deleted.
do $$
declare a record; n integer := 0;
begin
  for a in
    select x.id, x.business_id, x.customer_id, x.start_time, au.trigger_config, b.timezone
      from public.appointments x
      join public.businesses b on b.id = x.business_id
      join lateral (select y.trigger_config from public.automations y where y.business_id = x.business_id and y.trigger_type = 'appointment_reminder'
                     and y.status = 'active' limit 1) au on true
     where x.start_time > now() and x.status in ('scheduled', 'confirmed') and coalesce(x.booking_state, 'confirmed') = 'confirmed'
       and public.zella_channel_supported('appointment_reminder', au.trigger_config ->> 'channel')
       and exists (select 1 from public.appointment_reminders r where r.appointment_id = x.id and r.kind = 'reminder' and r.status = 'pending' and r.due_at > now())
  loop
    if (select coalesce(array_agg(r.hours_before::text || '@' || r.due_at::text order by r.due_at, r.hours_before), '{}')
          from public.appointment_reminders r where r.appointment_id = a.id and r.kind = 'reminder' and r.status = 'pending' and r.due_at > now())
       is distinct from
       (select coalesce(array_agg(pl.hours_before::text || '@' || pl.due_at::text order by pl.due_at, pl.hours_before), '{}')
          from public.zella_reminder_plan(a.start_time, now(), public.zella_reminder_offsets(a.business_id, a.trigger_config), a.timezone,
                                          public.zella_recipient_timezone(a.customer_id, a.business_id)) pl) then
      perform public.zella_replan_reminders(a.id, 'reminder_times_applied');
      n := n + 1;
    end if;
  end loop;
  raise notice 'zella_reminder_times: % appointments had their waiting reminders recalculated', n;
end $$;

commit;
