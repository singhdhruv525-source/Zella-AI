-- Zella Voice: checking in ends the reminders still waiting for that appointment (REQ-CHK-04; audit R5-2, 23 Dec 2026).
-- WHAT WAS WRONG: only a cancelled, missed or completed appointment ended them, so a customer checked in early still got "see you soon".
-- WHAT IT DOES:
--   zella_appointment_after: when checked_in_at is set, by any path (Checked in, In service, Completed, a direct write), the reminders
--     that still wait become cancelled, error appointment_checked_in. One being sent, sent or held as unknown is never touched.
--     Undoing a check-in before the visit puts those back that are still ahead: the visit didn't happen yet, so the person should get
--     the reminder the mistake took away. One whose time passed meanwhile stays cancelled, never sent late.
--   zella_claim_reminders: a reminder of a checked in appointment (queued after the check-in) is cancelled, not sent.
-- VERSION GUARD (DB-3): each function is production's or this file's; originals in zella_function_archive. Another open change to
--   zella_claim_reminders must be rebuilt on this one, or this on it: whichever is applied second refuses otherwise.
-- TESTS: tests/checkin_ends_reminders/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_checkin_ends_reminders_rollback.sql.
-- Read committed only, under the zella_schema_change lock, 2 second lock wait, safe to run twice (DB-2). Grants unchanged.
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

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_appointment_after()": [
        "f92499b1f61c7e85860a79a680116abc",
        "f82790b91ca458fd2c799fd0d900a62b"
    ],
    "public.zella_claim_reminders(integer,text)": [
        "8d7677bcc94527403006067512e9ecf8",
        "b7a18ec7aa54dc9803efa4ba07ca1bb6"
    ]
  }';   -- production's version, this file's
  made constant jsonb := '{}';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_checkin_ends_reminders', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_checkin_ends_reminders' and z.signature = s
                    and z.definition_md5 = known -> s ->> 0 and md5(z.definition) = known -> s ->> 0) then
      raise exception 'VERSION_MISMATCH: the archived original of % is missing or different', s;
    end if;
  end loop;
end $$;

CREATE OR REPLACE FUNCTION public.zella_appointment_after()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}'::jsonb end; v_new jsonb := to_jsonb(new);
        v_time_changed boolean := tg_op = 'UPDATE' and new.start_time is distinct from old.start_time;
        v_status_changed boolean := tg_op = 'UPDATE' and new.status is distinct from old.status;
        v_state_changed boolean := tg_op = 'UPDATE' and coalesce(v_new ->> 'booking_state', '') is distinct from coalesce(v_old ->> 'booking_state', '');
        v_auto record; v_tz text; v_who text;
begin
  select coalesce(nullif(trim(coalesce(c.first_name,'') || ' ' || coalesce(c.last_name,'')), ''), new.title) into v_who from public.customers c where c.id = new.customer_id;
  v_who := coalesce(v_who, new.title);

  if tg_op = 'INSERT' then
    if new.status in ('scheduled', 'confirmed') then perform public.zella_replace_reminders(new.id, true, 'booked'); end if;
    return new;
  end if;

  if new.status in ('cancelled', 'no_show', 'completed') and v_status_changed then
    update public.appointment_reminders set status = 'cancelled', error = 'appointment_' || new.status where appointment_id = new.id and status = 'pending';
  end if;

  /* zella_checkin_ends_reminders (REQ-CHK-04): whoever is here needs no reminder, whichever path checked them in. Only what still
     waits: one handed to the provider or held as unknown stays as it is */
  if new.checked_in_at is not null and old.checked_in_at is null then
    update public.appointment_reminders set status = 'cancelled', error = 'appointment_checked_in' where appointment_id = new.id and status = 'pending';
  elsif new.checked_in_at is null and old.checked_in_at is not null and new.status in ('scheduled', 'confirmed') and new.start_time > now() then
    -- undone before the visit: a mistake, so what that check-in cancelled waits again, if its time is still ahead (the booking
    -- message always) and it was made for the present time of the visit
    update public.appointment_reminders r set status = 'pending', error = null
     where r.id in (select distinct on (x.kind, coalesce(x.hours_before, 0)) x.id from public.appointment_reminders x
                     where x.appointment_id = new.id and x.status = 'cancelled' and x.error = 'appointment_checked_in'
                       and (x.due_at > now() or x.kind = 'confirmation') and x.created_at >= coalesce(new.rescheduled_at, '-infinity')
                     order by x.kind, coalesce(x.hours_before, 0), x.created_at desc)
       and not exists (select 1 from public.appointment_reminders l where l.appointment_id = new.id and l.kind = r.kind
                         and coalesce(l.hours_before, 0) = coalesce(r.hours_before, 0) and l.status in ('pending', 'sending', 'unknown'));
  end if;

  if new.status = 'cancelled' and v_status_changed then
    perform public.zella_notify(new.business_id, 'appointment_cancelled', 'Appointment cancelled', v_who || ' cancelled.' || coalesce(' ' || new.cancel_reason, ''), 'info', 'calendar', new.id);
    -- release the slot: offer it to people on the waitlist if the business turned that on
    perform public.zella_offer_slot(new.business_id, new.start_time, new.end_time, new.staff_id, new.customer_id);
  elsif new.status in ('scheduled', 'confirmed') and (v_time_changed or (v_status_changed and old.status in ('cancelled', 'no_show')) or (v_state_changed and new.booking_state = 'confirmed')) then
    perform public.zella_replace_reminders(new.id, v_time_changed or v_state_changed, case when v_time_changed then 'rescheduled' else 'booked' end);
    if v_time_changed then
      perform public.zella_notify(new.business_id, 'appointment_rescheduled', 'Appointment rescheduled', v_who || ' moved to a new time.', 'info', 'calendar', new.id);
      -- the old slot is free again
      if old.start_time > now() then perform public.zella_offer_slot(new.business_id, old.start_time, old.end_time, old.staff_id, new.customer_id); end if;
    end if;
  end if;

  -- post-appointment follow-up (feedback, thank you, maintenance reminder)
  if new.status = 'completed' and v_status_changed and new.customer_id is not null then
    select x.* into v_auto from public.automations x where x.business_id = new.business_id and x.trigger_type = 'post_appointment_follow_up' and x.status = 'active' limit 1;
    if v_auto.id is not null and exists (select 1 from public.customers c where c.id = new.customer_id and not coalesce(c.do_not_contact, false) and public.zella_digits(c.phone) is not null) then
      select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = new.business_id;
      insert into public.followup_tasks (business_id, customer_id, appointment_id, kind, channel, due_at, max_attempts)
      values (new.business_id, new.customer_id, new.id, 'post_appointment_follow_up', case v_auto.trigger_config ->> 'channel' when 'call' then 'call' when 'email' then (case when public.zella_valid_email((select x.email from public.customers x where x.id = new.customer_id)) then 'email' else 'sms' end) else 'sms' end /* zella_message_settings_fix */,
              /* zella_contact_window */ public.zella_contact_window(public.zella_contact_class(v_auto.trigger_config ->> 'channel', 'post_appointment_follow_up'), new.business_id, new.customer_id,
                now() + make_interval(hours => coalesce((v_auto.trigger_config ->> 'hours_after')::integer, 24))), 1) on conflict do nothing;
    end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_claim_reminders(p_limit integer DEFAULT 25, p_channel text DEFAULT 'sms'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_res jsonb := '[]'::jsonb; r record; a record; c record; b record; v_staff text;
        v_channel text := case when p_channel = 'email' then 'email' else 'sms' end;
        v_phone_ok boolean; v_email_ok boolean; v_rtz text; v_next timestamptz;
begin
  for r in select * from public.appointment_reminders where status = 'pending' and due_at <= now() and channel = v_channel order by due_at
           limit greatest(1, least(coalesce(p_limit, 25), 100)) for update skip locked loop
    select * into a from public.appointments where id = r.appointment_id;
    select * into c from public.customers where id = r.customer_id;
    select id, name, public.zella_subject_time_zone(id) as tz, suspended_at, cancelled_at into b from public.businesses where id = r.business_id;
    if a.checked_in_at is not null then   /* zella_checkin_ends_reminders: one queued after the check-in */
      update public.appointment_reminders set status = 'cancelled', error = 'appointment_checked_in' where id = r.id; continue;
    end if;
    if a.id is null or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or (r.kind in ('reminder', 'confirmation_request') and a.start_time <= now()) then
      update public.appointment_reminders set status = 'skipped', error = 'appointment_no_longer_active' where id = r.id; continue;
    end if;
    /* zella_reminder_times: a reminder goes only between 07:00 and 21:00 in the recipient's time (COM-3); a late one
       waits for the next 07:00 if that is still before the visit, otherwise it is skipped, never sent at night */
    if r.kind = 'reminder' then
      v_next := public.zella_contact_next('reminder', r.business_id, r.customer_id, now());   /* zella_contact_window: the business's clock, the night check on top (AA21) */
      if v_next is null then   /* AA26: no allowed time before or after: skipped, one staff task */
        update public.appointment_reminders set status = 'skipped', error = 'no_allowed_time' where id = r.id;
        perform public.zella_contact_no_time(r.business_id, r.customer_id, r.id, 'appointment reminder'); continue;
      end if;
      if v_next > now() then
        if v_next < a.start_time then
          update public.appointment_reminders set due_at = v_next where id = r.id;
        else
          update public.appointment_reminders set status = 'skipped', error = 'no_time_before_visit' where id = r.id;   -- AA22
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
    /* zella_reminder_unknown: a reminder on a channel its automation no longer sends with is never sent, whichever path
       queued it (CodeAnt P2 on #677) */
    if public.zella_reminder_channel_stale(r.id) then
      update public.appointment_reminders set status = 'skipped', error = 'channel_changed' where id = r.id; continue;
    end if;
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
      'customer', jsonb_build_object('id', c.id, 'first_name', c.first_name, 'phone', c.phone, 'email', c.email, 'timezone', c.timezone, 'preferred_contact', to_jsonb(c) ->> 'preferred_contact'),
      'appointment', jsonb_build_object('id', a.id, 'title', a.title, 'start_time', a.start_time, 'end_time', a.end_time, 'staff', v_staff)));
  end loop;
  return v_res;
end $function$;

-- each came out as this file's version, or nothing changes
do $$
declare s text;
  want constant jsonb := '{
    "public.zella_appointment_after()": "f82790b91ca458fd2c799fd0d900a62b",
    "public.zella_claim_reminders(integer,text)": "b7a18ec7aa54dc9803efa4ba07ca1bb6"
  }';
begin
  for s in select jsonb_object_keys(want) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> want ->> s then raise exception 'VERSION_MISMATCH: % came out different', s; end if;
  end loop;
end $$;
commit;
