-- Undoes sql/zella_reminder_times.sql: puts back production's versions (1 Dec 2026) of zella_replace_reminders,
-- zella_resync_reminders and zella_claim_reminders, exactly as they were (their md5 is checked by tests/timezones/run.sh),
-- and drops the triggers zella_reminder_hours_check, zella_customer_timezone_replan and zella_business_timezone_replan
-- and the eight functions the file added. Only if every function is that file's version or already gone (otherwise
-- ROLLBACK_DRIFT and nothing changes). No row is changed or deleted (DB-4): waiting reminders keep the times they were
-- given (including those recalculated when the file was applied, error 'reminder_times_applied' on the replaced ones);
-- a reminder skipped as outside_contact_hours stays skipped. Afterwards reminders are planned as before (no
-- 07:00-21:00 window, 24 real hours a day, a flat 24 hours when a business has no times) and any number of times
-- from 0.25 to 48 is accepted again. Then sql/rollback/zella_customer_timezone_rollback.sql can run. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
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
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null or not (md5(pg_get_functiondef(to_regprocedure(s))) in (replaced -> s ->> 0, replaced -> s ->> 1)) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
end $$;

drop trigger if exists zella_reminder_hours_check on public.automations;
drop trigger if exists zella_customer_timezone_replan on public.customers;
drop trigger if exists zella_business_timezone_replan on public.businesses;

-- production's versions, as pg_get_functiondef printed them on 1 Dec 2026
CREATE OR REPLACE FUNCTION public.zella_replace_reminders(p_appointment_id uuid, p_send_confirmation boolean DEFAULT false, p_reason text DEFAULT 'booked'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; v_rem record; v_conf record; v_hours numeric[]; h numeric;
begin
  update public.appointment_reminders set status = 'cancelled', error = 'replaced' where appointment_id = p_appointment_id and status in ('pending');
  select * into a from public.appointments where id = p_appointment_id;
  if not found or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or a.start_time <= now() then return; end if;

  select x.* into v_rem from public.automations x where x.business_id = a.business_id and x.trigger_type = 'appointment_reminder' and x.status = 'active' limit 1;
  if v_rem.id is not null and public.zella_channel_supported('appointment_reminder', v_rem.trigger_config ->> 'channel') then /* zella_channel_review */
    v_hours := case when v_rem.trigger_config ? 'hours_before' and jsonb_typeof(v_rem.trigger_config -> 'hours_before') = 'array'
                    then array(select jsonb_array_elements_text(v_rem.trigger_config -> 'hours_before')::numeric) else array[24]::numeric[] end;
    foreach h in array v_hours loop
      if a.start_time - make_interval(secs => h * 3600) > now() then
        insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel)
        values (a.business_id, a.id, a.customer_id, 'reminder', h, p_reason, a.start_time - make_interval(secs => h * 3600), (case when coalesce(v_rem.trigger_config ->> 'channel', 'sms') = 'email' then 'email' else 'sms' end) /* zella_message_settings_fix */) on conflict do nothing;
      end if;
    end loop;
  end if;
  -- the booking message. No "please confirm" message follows it: the customer only ever has the Reschedule button.
  select x.* into v_conf from public.automations x where x.business_id = a.business_id and x.trigger_type = 'appointment_confirmation' and x.status = 'active' limit 1;
  if v_conf.id is not null and p_send_confirmation and public.zella_channel_supported('appointment_confirmation', v_conf.trigger_config ->> 'channel') then
    insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, reason, due_at, channel)
    values (a.business_id, a.id, a.customer_id, 'confirmation', p_reason, now(), (case when coalesce(v_conf.trigger_config ->> 'channel', 'sms') = 'email' then 'email' else 'sms' end)) on conflict do nothing;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_resync_reminders(p_business_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; v_rem record; v_hours numeric[]; h numeric; n integer := 0;
begin
  select x.* into v_rem from automations x where x.business_id = p_business_id and x.trigger_type = 'appointment_reminder' and x.status = 'active' limit 1;
  for a in select * from appointments where business_id = p_business_id and start_time > now() and status in ('scheduled', 'confirmed')
             and coalesce(booking_state, 'confirmed') = 'confirmed' loop
    update appointment_reminders set status = 'cancelled', error = 'settings_changed'
     where appointment_id = a.id and kind = 'reminder' and status = 'pending';
    if v_rem.id is not null and public.zella_channel_supported('appointment_reminder', v_rem.trigger_config ->> 'channel') then /* zella_channel_review */
      v_hours := case when jsonb_typeof(v_rem.trigger_config -> 'hours_before') = 'array'
                      then array(select jsonb_array_elements_text(v_rem.trigger_config -> 'hours_before')::numeric) else array[24]::numeric[] end;
      foreach h in array v_hours loop
        if a.start_time - make_interval(secs => h * 3600) > now() then
          insert into appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel)
          values (a.business_id, a.id, a.customer_id, 'reminder', h, 'settings_changed', a.start_time - make_interval(secs => h * 3600),
                  case when v_rem.trigger_config ->> 'channel' = 'email' then 'email' else 'sms' end)
          on conflict do nothing;
        end if;
      end loop;
    end if;
    n := n + 1;
  end loop;
  return n;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_claim_reminders(p_limit integer DEFAULT 25, p_channel text DEFAULT 'sms'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_res jsonb := '[]'::jsonb; r record; a record; c record; b record; v_staff text;
        v_channel text := case when p_channel = 'email' then 'email' else 'sms' end;
        v_phone_ok boolean; v_email_ok boolean;
begin
  for r in select * from public.appointment_reminders where status = 'pending' and due_at <= now() and channel = v_channel order by due_at
           limit greatest(1, least(coalesce(p_limit, 25), 100)) for update skip locked loop
    select * into a from public.appointments where id = r.appointment_id;
    select * into c from public.customers where id = r.customer_id;
    select id, name, coalesce(timezone, 'America/New_York') as tz, suspended_at, cancelled_at into b from public.businesses where id = r.business_id;
    if a.id is null or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or (r.kind in ('reminder', 'confirmation_request') and a.start_time <= now()) then
      update public.appointment_reminders set status = 'skipped', error = 'appointment_no_longer_active' where id = r.id; continue;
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
end $function$;

drop function if exists public.zella_reminder_timezone_trg();
drop function if exists public.zella_reminder_hours_trg();
drop function if exists public.zella_replan_reminders(uuid, text);
drop function if exists public.zella_schedule_reminders(uuid, jsonb, text);
drop function if exists public.zella_reminder_offsets(uuid, jsonb);
drop function if exists public.zella_reminder_plan(timestamptz, timestamptz, numeric[], text, text);
drop function if exists public.zella_reminder_offsets_valid(jsonb);
drop function if exists public.zella_reminder_window(timestamptz, text, text);
commit;
