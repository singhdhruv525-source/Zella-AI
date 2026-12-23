-- zella_hold_reminder (sql/zella_reminder_unknown.sql, after sql/zella_envelope_reminders.sql): a reminder whose provider
-- gave no answer is held as 'unknown' (ARC-4), never retried, never freed by the stuck-work sweep, with one urgent
-- platform alert naming it. Test data only; rolled back at the end. Stops with an error on the first wrong answer.
\set ON_ERROR_STOP 1
begin;
insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-000000000001', 'Test Unknown A'), ('d6770000-0000-0000-0000-000000000002', 'Test Unknown B');
-- a zone where it is now midday, and one where it is now 23:00 (night)
create temp table zt_tz on commit drop as
  select (select name from pg_timezone_names where name ~ '^Etc/GMT[+-][0-9]+$' and extract(hour from now() at time zone name) = 12 limit 1) day_tz,
         (select name from pg_timezone_names where name ~ '^Etc/GMT[+-][0-9]+$' and extract(hour from now() at time zone name) = 23 limit 1) night_tz;
-- the businesses' own clock is the day zone: since zella_recipient_timezone is live the business's zone wins over the
-- appointment's, so the reminder is due now whatever hour the test runs (deploy session, 20 Dec 2026)
update public.businesses set timezone = (select day_tz from zt_tz) where id in ('d6770000-0000-0000-0000-000000000001', 'd6770000-0000-0000-0000-000000000002');
-- A texts from its own number with an approved registration, as every business must now (zella_text_sender: no_own_number)
insert into public.business_phone_numbers (business_id, e164, status) values ('d6770000-0000-0000-0000-000000000001', '+15555550699', 'active');
do $zt$ begin   -- a copy from before texting registrations has no such table, and no such rule either
  if to_regclass('public.texting_registrations') is not null then
    execute $q$insert into public.texting_registrations (business_id, status, submitted_at, approved_at)
      values ('d6770000-0000-0000-0000-000000000001', 'approved', now() - interval '2 days', now() - interval '1 day')$q$;
  end if;
end $zt$;
create temp table zt_next7 on commit drop as   -- the next 07:00 in the night zone
  select ((((now() at time zone night_tz)::date + 1) + time '07:00') at time zone night_tz) at7, night_tz from zt_tz;
-- the platform's reminder text names the date and the time (as every shipped one does, sql/zella_industry_templates.sql)
insert into public.message_templates (business_id, industry_id, key, channel, locale, body)
  values (null, null, 'appointment_reminder', 'sms', 'en-US', 'Hi {{first_name}}, a reminder of your {{appointment}} at {{business}} on {{date}} at {{time}}.{{reschedule_line}} Reply STOP to opt out.');
insert into public.appointments (id, business_id, title, status, start_time, end_time, timezone)
  values ('d6770000-0000-0000-0000-0000000000a1', 'd6770000-0000-0000-0000-000000000001', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour', (select day_tz from zt_tz));
delete from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000a1';
-- claimed with the token 'tok' over an hour ago, as a reminder the sweep would free
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status, attempts, claim_token_hash)
  select ('d6770000-0000-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'd6770000-0000-0000-0000-000000000001',
         'd6770000-0000-0000-0000-0000000000a1', 'reminder', 'sms', n, now() - interval '2 hours', 'sending', 1,
         encode(sha256(convert_to('tok', 'UTF8')), 'hex')
    from generate_series(1, 4) n;
do $$
declare r text;
begin
  r := public.zella_hold_reminder('d6770000-0000-0000-0000-000000000101', 'd6770000-0000-0000-0000-000000000001', 'tok', 'No answer from the provider (timed out).');
  if r <> 'unknown' or (select status <> 'unknown' or claim_token_hash is not null or error is null from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000101') then
    raise exception 'FAIL hold: %', r;
  end if;
  if (select count(*) from public.platform_alerts where kind = 'reminder_unknown' and business_id = 'd6770000-0000-0000-0000-000000000001'
        and meta ->> 'reminder_id' = 'd6770000-0000-0000-0000-000000000101' and severity = 'urgent') <> 1 then
    raise exception 'FAIL the alert does not name the reminder';
  end if;
  raise notice 'PASS a held reminder is unknown, its claim cleared, with one urgent alert naming it';
  -- the same token can't act on it again, and a second hold changes nothing
  r := public.zella_hold_reminder('d6770000-0000-0000-0000-000000000101', 'd6770000-0000-0000-0000-000000000001', 'tok', 'again');
  if r <> 'CLAIM_LOST' then raise exception 'FAIL second hold: %', r; end if;
  raise notice 'PASS a second hold is CLAIM_LOST and changes nothing';
  -- another business's envelope is refused, and a wrong token is CLAIM_LOST
  begin
    perform public.zella_hold_reminder('d6770000-0000-0000-0000-000000000102', 'd6770000-0000-0000-0000-000000000002', 'tok', 'x');
    raise exception 'FAIL another business held it';
  exception when sqlstate '23514' then null;
  end;
  if public.zella_hold_reminder('d6770000-0000-0000-0000-000000000102', 'd6770000-0000-0000-0000-000000000001', 'not-tok', 'x') <> 'CLAIM_LOST' then
    raise exception 'FAIL a wrong token';
  end if;
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000102') <> 'sending' then raise exception 'FAIL refused holds changed it'; end if;
  raise notice 'PASS another business''s envelope is refused (TENANT_MISMATCH) and a wrong token is CLAIM_LOST';
end $$;
-- the stuck-work sweep frees reminders stuck in sending, never an unknown one; the claim never takes it
select public.zella_check_engine_health();
do $$ begin
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000101') <> 'unknown' then
    raise exception 'FAIL the sweep freed a held reminder';
  end if;
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000103') <> 'pending' then
    raise exception 'FAIL the sweep test is not a real test (a stuck sending reminder was not freed)';
  end if;
  raise notice 'PASS the stuck-work sweep frees a stuck sending reminder but never an unknown one';
end $$;
-- the claim takes the freed one, never the unknown one
select public.zella_claim_reminders_enveloped(50, 'sms');
do $$ begin
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000101') <> 'unknown' then
    raise exception 'FAIL the claim took a held reminder';
  end if;
  raise notice 'PASS the claim never takes an unknown reminder';
end $$;
-- a person resolves an unknown reminder (ARC-4: reconciled with the provider, then done or back to pending): a Zella
-- Voice admin with comms.manage and two step sign in, through zella_reminder_reconcile; audited, the note's words never
-- in the business's audit row (TEN-9). "Not sent" frees the lost attempt's message log row, so the resend is a real
-- send, never a "duplicate" that marks it sent with nothing going out (NN-11).
-- an invited admin account that has never signed in (accepted as a new admin, as in the release rehearsal's seed)
insert into auth.users (id, email, email_confirmed_at, invited_at, last_sign_in_at) values ('d6770000-0000-0000-0000-0000000000e1', 'ops@unknown.test', now(), now(), null),
  ('d6770000-0000-0000-0000-0000000000e2', 'owner@unknown.test', now(), null, null);
insert into public.profiles (id) values ('d6770000-0000-0000-0000-0000000000e1'), ('d6770000-0000-0000-0000-0000000000e2') on conflict do nothing;
insert into public.platform_admins (user_id, role, is_active) values ('d6770000-0000-0000-0000-0000000000e1', 'super_admin', true);
insert into public.business_members (business_id, user_id, role, status) values ('d6770000-0000-0000-0000-000000000001', 'd6770000-0000-0000-0000-0000000000e2', 'owner', 'active');
-- the lost attempt's message, logged under the reminder's key
-- to the reminder's customer's own number (the dispatch destination rule, applied 8 Dec 2026)
insert into public.customers (id, business_id, first_name, phone) values ('d6770000-0000-0000-0000-0000000000c1', 'd6770000-0000-0000-0000-000000000001', 'Rena', '+15555550601');
insert into public.sms_messages (business_id, customer_id, direction, status, to_number, message_body, metadata)
values ('d6770000-0000-0000-0000-000000000001', 'd6770000-0000-0000-0000-0000000000c1', 'outbound', 'queued', '+15555550601', 'Reminder', jsonb_build_object('dedupe_key', 'reminder:d6770000-0000-0000-0000-000000000101'));
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e2","role":"authenticated","aal":"aal2"}', true);
do $$ begin
  begin
    perform public.zella_reminder_reconcile('d6770000-0000-0000-0000-000000000101', false, 'checked');
    raise exception 'FAIL the business owner reconciled';
  exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if;
  end;
end $$;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal1"}', true);
do $$ begin
  begin
    perform public.zella_reminder_reconcile('d6770000-0000-0000-0000-000000000101', false, 'checked');
    raise exception 'FAIL reconciled without two step sign in';
  exception when others then if sqlerrm not like 'MFA_REQUIRED%' then raise; end if;
  end;
end $$;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
do $$
declare r jsonb;
begin
  r := public.zella_reminder_reconcile('d6770000-0000-0000-0000-000000000101', false, 'Checked Telnyx: no message 4411');
  if r ->> 'status' <> 'pending' then raise exception 'FAIL not sent: %', r; end if;
  raise notice 'PASS only a Zella Voice admin with comms.manage and two step sign in reconciles; not sent puts it back to pending';
end $$;
reset role;
do $$
declare l jsonb;
begin
  if (select status <> 'pending' or due_at > now() from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000101') then
    raise exception 'FAIL not sent: the reminder is not due again';
  end if;
  -- the resend logs under the same key: it is queued again, never a duplicate
  l := public.zella_log_outbound_sms('d6770000-0000-0000-0000-000000000001', 'd6770000-0000-0000-0000-0000000000c1', '+15555550601', '+15555550699', 'Reminder', 'reminder:d6770000-0000-0000-0000-000000000101', 'queued', '{}'::jsonb);
  if (l ->> 'duplicate')::boolean then raise exception 'FAIL the resend was a duplicate: %', l; end if;
  if (select count(*) from public.audit_logs where business_id = 'd6770000-0000-0000-0000-000000000001' and action = 'reminder.reconciled'
        and new_data ->> 'status' = 'pending' and (new_data ->> 'note_given')::boolean
        and (coalesce(old_data::text, '') || coalesce(new_data::text, '')) not like '%4411%') <> 1 then
    raise exception 'FAIL audit';
  end if;
  raise notice 'PASS not sent: due again, the resend is a real send (never a duplicate), audited without the note''s words';
end $$;
-- sent: the reminder is done; only an unknown reminder can be reconciled
update public.appointment_reminders set status = 'unknown' where id = 'd6770000-0000-0000-0000-000000000104';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
do $$
declare r jsonb;
begin
  r := public.zella_reminder_reconcile('d6770000-0000-0000-0000-000000000104', true, null);
  if r ->> 'status' <> 'sent' then raise exception 'FAIL sent: %', r; end if;
  begin
    perform public.zella_reminder_reconcile('d6770000-0000-0000-0000-000000000104', true, null);
    raise exception 'FAIL reconciled a reminder that is not unknown';
  exception when others then if sqlerrm not like 'NOT_UNKNOWN%' then raise; end if;
  end;
  raise notice 'PASS sent marks it sent; a reminder that is not unknown is refused (NOT_UNKNOWN)';
end $$;
-- an email reminder: refused by this file alone (its log is email_messages); since sql/zella_email_same_key.sql (applied 23 Dec 2026) it is
-- resolved as a text is. Tried and undone, so what follows starts the same in both
reset role;
do $$ declare v_new boolean := (select prosrc like '%zella_email_same_key%' from pg_proc where oid = 'public.zella_reminder_reconcile(uuid,boolean,text)'::regprocedure);
begin
  update public.appointment_reminders set status = 'unknown', channel = 'email' where id = 'd6770000-0000-0000-0000-000000000103';
  begin
    perform public.zella_reminder_reconcile('d6770000-0000-0000-0000-000000000103', true, null);
    if not v_new then raise exception 'FAIL an email reminder was reconciled'; end if;
    if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000103') <> 'sent' then raise exception 'FAIL an email reminder marked sent is not sent'; end if;
    raise exception 'zz_undo';
  exception when others then
    if sqlerrm <> 'zz_undo' and (v_new or sqlerrm not like 'CHANNEL_NOT_SUPPORTED%') then raise; end if;
  end;
  raise notice 'PASS an email reminder: %', case when v_new then 'an unknown one can be marked sent (zella_email_same_key)' else 'refused (CHANNEL_NOT_SUPPORTED)' end;
end $$;
reset role;
-- "not sent" hours later: a reminder whose appointment has started meanwhile is never queued again, and the claim sends
-- nothing for it (COM-6, COM-15)
update public.appointments set start_time = now() - interval '1 hour', end_time = now() where id = 'd6770000-0000-0000-0000-0000000000a1';
update public.appointment_reminders set status = 'unknown', channel = 'sms' where id = 'd6770000-0000-0000-0000-000000000103';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-000000000103', false, null);
reset role;
select public.zella_claim_reminders_enveloped(50, 'sms');
do $$ begin
  if (select status <> 'cancelled' from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000103')
     or exists (select 1 from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000a1' and status in ('pending', 'sending')) then
    raise exception 'FAIL a reminder for an appointment that started was queued again';
  end if;
  raise notice 'PASS not sent after the appointment started: never queued again, nothing sent';
end $$;
-- a replan never schedules a second reminder beside an unknown one (CodeAnt P2 on #677): the moved booking's replace
-- and the settings resync skip the slot an unknown reminder holds (appointment_reminders_one_live_idx covers
-- 'unknown'), so nothing is sent for it until a person reconciles the lost attempt; the other slots are planned.
-- Then the reconcile plans the booking's reminders again for its current time (the owner, 6 Dec 2026: a customer never
-- misses the reminder for their real booking time, nor gets a wrong one; COM-15), whatever the answer:
--   M1 moved, then sent:      the reminder for the new time is planned (24 hours and 2 hours before it)
--   M2 moved, then not sent:  exactly one pending reminder per slot, for the new time; nothing goes out at once
--   S1 not moved, then sent:  nothing extra (the 24 hour slot is past; the 2 hour one stays the only one)
--   N1 not moved, not sent, a later reminder still coming: nothing at once, the later one stays
--   C1 cancelled booking, not sent: nothing queued
--   D1 not moved, not sent, no later reminder (24 hours only): it goes out now, once (never no reminder at all),
--      inside 07:00-21:00 in the recipient's zone (COM-3)
--   D2 the same at night in the recipient's zone: due at the next 07:00 there, still more than an hour before the visit
--   D3 the same with the visit under an hour away: none (COM-15)
--   D4 the same at night with the visit less than an hour after the next 07:00: none (never past the visit, COM-15)
-- (each zone is picked so the case holds whenever the test runs: Etc/GMT zones cover every hour)
insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-000000000003', 'Test Unknown C'), ('d6770000-0000-0000-0000-000000000004', 'Test Unknown D'),
  ('d6770000-0000-0000-0000-000000000005', 'Test Unknown E'), ('d6770000-0000-0000-0000-000000000006', 'Test Unknown F'), ('d6770000-0000-0000-0000-000000000007', 'Test Unknown G'),
  ('d6770000-0000-0000-0000-000000000008', 'Test Unknown H');
-- H's own reminder text says "tomorrow": true only at its slot, so the catch-up never sends it at another time
insert into public.message_templates (business_id, key, channel, locale, body)
  values ('d6770000-0000-0000-0000-000000000008', 'appointment_reminder', 'sms', 'en-US', 'Hi {{first_name}}, see you tomorrow at {{time}} at {{business}}. Reply STOP to opt out.');
insert into public.appointments (id, business_id, title, status, start_time, end_time) values
  ('d6770000-0000-0000-0000-0000000000c1', 'd6770000-0000-0000-0000-000000000003', 'M1', 'confirmed', now() + interval '3 days', now() + interval '3 days 1 hour'),
  ('d6770000-0000-0000-0000-0000000000c2', 'd6770000-0000-0000-0000-000000000003', 'M2', 'confirmed', now() + interval '3 days 3 hours', now() + interval '3 days 4 hours'),
  ('d6770000-0000-0000-0000-0000000000c3', 'd6770000-0000-0000-0000-000000000003', 'S1', 'confirmed', now() + interval '23 hours', now() + interval '24 hours'),
  ('d6770000-0000-0000-0000-0000000000c4', 'd6770000-0000-0000-0000-000000000003', 'N1', 'confirmed', now() + interval '21 hours', now() + interval '22 hours'),
  ('d6770000-0000-0000-0000-0000000000c5', 'd6770000-0000-0000-0000-000000000003', 'C1', 'confirmed', now() + interval '19 hours', now() + interval '20 hours'),
  ('d6770000-0000-0000-0000-0000000000d1', 'd6770000-0000-0000-0000-000000000004', 'D1', 'confirmed', now() + interval '23 hours', now() + interval '24 hours'),
  ('d6770000-0000-0000-0000-0000000000d2', 'd6770000-0000-0000-0000-000000000005', 'D2', 'confirmed', (select at7 from zt_next7) + interval '3 hours', (select at7 from zt_next7) + interval '4 hours'),
  ('d6770000-0000-0000-0000-0000000000d3', 'd6770000-0000-0000-0000-000000000006', 'D3', 'confirmed', now() + interval '50 minutes', now() + interval '110 minutes'),
  ('d6770000-0000-0000-0000-0000000000d4', 'd6770000-0000-0000-0000-000000000007', 'D4', 'confirmed', (select at7 from zt_next7) + interval '30 minutes', (select at7 from zt_next7) + interval '90 minutes'),
  ('d6770000-0000-0000-0000-0000000000d5', 'd6770000-0000-0000-0000-000000000008', 'D5', 'confirmed', now() + interval '23 hours', now() + interval '24 hours');
update public.appointments set timezone = (select day_tz from zt_tz) where id in ('d6770000-0000-0000-0000-0000000000d1', 'd6770000-0000-0000-0000-0000000000d3', 'd6770000-0000-0000-0000-0000000000d5');
update public.appointments set timezone = (select night_tz from zt_tz) where id in ('d6770000-0000-0000-0000-0000000000d2', 'd6770000-0000-0000-0000-0000000000d4');
-- each business's own clock is its bookings' zone (the business's zone wins since zella_recipient_timezone), so the
-- day and night cases hold whatever hour the test runs
update public.businesses set timezone = (select day_tz from zt_tz) where id in ('d6770000-0000-0000-0000-000000000003', 'd6770000-0000-0000-0000-000000000004',
  'd6770000-0000-0000-0000-000000000006', 'd6770000-0000-0000-0000-000000000008');
update public.businesses set timezone = (select night_tz from zt_tz) where id in ('d6770000-0000-0000-0000-000000000005', 'd6770000-0000-0000-0000-000000000007');
delete from public.appointment_reminders where business_id in ('d6770000-0000-0000-0000-000000000003', 'd6770000-0000-0000-0000-000000000004',
  'd6770000-0000-0000-0000-000000000005', 'd6770000-0000-0000-0000-000000000006', 'd6770000-0000-0000-0000-000000000007', 'd6770000-0000-0000-0000-000000000008');
-- each booking's 24 hour reminder was being sent an hour ago (M1 and M2 for their old time) and its answer was lost
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status)
  select ('d6770000-0000-0000-0000-0000000001' || right(a::text, 2))::uuid, b, a, 'reminder', 'sms', 24, now() - interval '1 hour', 'unknown'
    from (values ('d6770000-0000-0000-0000-0000000000c1'::uuid, 'd6770000-0000-0000-0000-000000000003'::uuid), ('d6770000-0000-0000-0000-0000000000c2', 'd6770000-0000-0000-0000-000000000003'),
                 ('d6770000-0000-0000-0000-0000000000c3', 'd6770000-0000-0000-0000-000000000003'), ('d6770000-0000-0000-0000-0000000000c4', 'd6770000-0000-0000-0000-000000000003'),
                 ('d6770000-0000-0000-0000-0000000000c5', 'd6770000-0000-0000-0000-000000000003'), ('d6770000-0000-0000-0000-0000000000d1', 'd6770000-0000-0000-0000-000000000004'),
                 ('d6770000-0000-0000-0000-0000000000d2', 'd6770000-0000-0000-0000-000000000005'), ('d6770000-0000-0000-0000-0000000000d3', 'd6770000-0000-0000-0000-000000000006'),
                 ('d6770000-0000-0000-0000-0000000000d4', 'd6770000-0000-0000-0000-000000000007'), ('d6770000-0000-0000-0000-0000000000d5', 'd6770000-0000-0000-0000-000000000008')) v(a, b);
-- the reminder settings (saving them resyncs the business's reminders too)
insert into public.automations (business_id, name, trigger_type, status, trigger_config) values
  ('d6770000-0000-0000-0000-000000000003', 'Reminders', 'appointment_reminder', 'active', '{"channel": "sms", "hours_before": [24, 2]}'),
  ('d6770000-0000-0000-0000-000000000004', 'Reminders', 'appointment_reminder', 'active', '{"channel": "sms", "hours_before": [24]}'),
  ('d6770000-0000-0000-0000-000000000005', 'Reminders', 'appointment_reminder', 'active', '{"channel": "sms", "hours_before": [24]}'),
  ('d6770000-0000-0000-0000-000000000006', 'Reminders', 'appointment_reminder', 'active', '{"channel": "sms", "hours_before": [24]}'),
  ('d6770000-0000-0000-0000-000000000007', 'Reminders', 'appointment_reminder', 'active', '{"channel": "sms", "hours_before": [24]}'),
  ('d6770000-0000-0000-0000-000000000008', 'Reminders', 'appointment_reminder', 'active', '{"channel": "sms", "hours_before": [24]}');
select public.zella_replace_reminders('d6770000-0000-0000-0000-0000000000c1', false, 'moved');
select public.zella_resync_reminders('d6770000-0000-0000-0000-000000000003');
do $$ begin
  if (select count(*) from public.appointment_reminders where business_id = 'd6770000-0000-0000-0000-000000000003' and kind = 'reminder' and hours_before = 24 and status <> 'unknown') <> 0
     or (select count(*) from public.appointment_reminders where business_id = 'd6770000-0000-0000-0000-000000000003' and status = 'unknown') <> 5 then
    raise exception 'FAIL a replan scheduled a second 24 hour reminder beside an unknown one';
  end if;
  if (select count(*) from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000c1' and kind = 'reminder' and hours_before = 2 and status = 'pending') <> 1 then
    raise exception 'FAIL the replan test is not a real test (the 2 hour reminder was not planned)';
  end if;
  raise notice 'PASS a replan (moved booking, settings resync) never adds a reminder beside an unknown one';
end $$;
update public.appointments set status = 'cancelled' where id = 'd6770000-0000-0000-0000-0000000000c5';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001c1', true, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001c2', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001c3', true, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001c4', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001c5', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d1', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d2', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d3', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d4', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d5', false, null);
reset role;
do $$
declare v_live text;
begin
  -- per booking: its live reminders as hours@due (rounded to the minute against the booking's start), oldest first
  create temp table zt_live on commit drop as
    select r.appointment_id a, string_agg(r.hours_before::int || '@' || case when r.due_at <= now() + interval '1 minute' then 'now'
                                        else round(extract(epoch from a.start_time - r.due_at) / 3600)::int || 'h_before' end, ',' order by r.hours_before desc) live
      from public.appointment_reminders r join public.appointments a on a.id = r.appointment_id
     where r.business_id in ('d6770000-0000-0000-0000-000000000003', 'd6770000-0000-0000-0000-000000000004', 'd6770000-0000-0000-0000-000000000005',
                             'd6770000-0000-0000-0000-000000000006', 'd6770000-0000-0000-0000-000000000007', 'd6770000-0000-0000-0000-000000000008') and r.status in ('pending', 'sending', 'unknown')
     group by r.appointment_id;
  select live into v_live from zt_live where a = 'd6770000-0000-0000-0000-0000000000c1';
  if v_live is distinct from '24@24h_before,2@2h_before' or (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001c1') <> 'sent' then
    raise exception 'FAIL M1 moved then sent: %', v_live;
  end if;
  select live into v_live from zt_live where a = 'd6770000-0000-0000-0000-0000000000c2';
  if v_live is distinct from '24@24h_before,2@2h_before' or (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001c2') <> 'cancelled' then
    raise exception 'FAIL M2 moved then not sent: %', v_live;
  end if;
  select live into v_live from zt_live where a = 'd6770000-0000-0000-0000-0000000000c3';
  if v_live is distinct from '2@2h_before' or (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001c3') <> 'sent' then
    raise exception 'FAIL S1 not moved then sent: %', v_live;
  end if;
  select live into v_live from zt_live where a = 'd6770000-0000-0000-0000-0000000000c4';
  if v_live is distinct from '2@2h_before' then raise exception 'FAIL N1 not moved, not sent, a later reminder coming: %', v_live; end if;
  if exists (select 1 from zt_live where a = 'd6770000-0000-0000-0000-0000000000c5') then raise exception 'FAIL C1 cancelled booking got a reminder'; end if;
  select live into v_live from zt_live where a = 'd6770000-0000-0000-0000-0000000000d1';
  if v_live is distinct from '24@now' or (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001d1') <> 'pending' then
    raise exception 'FAIL D1 not moved, not sent, nothing later: %', v_live;
  end if;
  -- D2: at night in the recipient's zone, due at the next 07:00 there (not now), before the visit by more than an hour
  if (select status <> 'pending' or due_at <> (select at7 from zt_next7) from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001d2') then
    raise exception 'FAIL D2 at night: % (expected pending at %)', (select status || ' ' || due_at from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001d2'), (select at7 from zt_next7);
  end if;
  if exists (select 1 from zt_live where a in ('d6770000-0000-0000-0000-0000000000d3', 'd6770000-0000-0000-0000-0000000000d4'))
     or (select count(*) from public.appointment_reminders where id in ('d6770000-0000-0000-0000-0000000001d3', 'd6770000-0000-0000-0000-0000000001d4') and status = 'cancelled') <> 2 then
    raise exception 'FAIL D3 or D4 (under an hour before the visit) got a reminder';
  end if;
  -- D5: the business's text says "tomorrow": no catch-up, the reminder stays cancelled
  if exists (select 1 from zt_live where a = 'd6770000-0000-0000-0000-0000000000d5')
     or (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001d5') <> 'cancelled' then
    raise exception 'FAIL D5 a reminder whose text says "tomorrow" was sent at another time than its slot';
  end if;
  -- "not sent" is cancelled, never failed: "Send again" refuses it, so the old slot never goes out beside the plan
  perform set_config('request.jwt.claims', '{}', true);
  begin
    perform public.zella_retry_failed('d6770000-0000-0000-0000-000000000003', 'reminder', 'd6770000-0000-0000-0000-0000000001c2');
    raise exception 'FAIL Send again re-queued a reminder reconciled as not sent';
  exception when others then if sqlerrm not like 'NOT_RETRYABLE%' then raise; end if;
  end;
  if (select error from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001c2') <> 'Not sent (checked with the provider); replaced by the current plan.' then
    raise exception 'FAIL the cancelled reminder does not say why';
  end if;
  if (select count(*) from public.audit_logs where action = 'reminder.reconciled' and business_id = 'd6770000-0000-0000-0000-000000000003') <> 5 then
    raise exception 'FAIL each reconcile is audited';
  end if;
  raise notice 'PASS the reconcile plans the booking''s reminders for its current time: moved then sent or not sent, not moved, cancelled, nothing later (now, or the next 07:00 at night, never under an hour before the visit, never with relative words); not sent is cancelled, never offered for Send again';
end $$;
-- D6 (TEN-8): the catch-up's wording check reads only the templates this business could be sent with. Here the
-- platform text is gone and only another business (C) has one of its own: I has nothing it could send, so no catch-up,
-- whatever C's rows say
delete from public.message_templates where business_id is null and key = 'appointment_reminder' and channel = 'sms';
insert into public.message_templates (business_id, key, channel, locale, body)
  values ('d6770000-0000-0000-0000-000000000003', 'appointment_reminder', 'sms', 'en-US', 'Hi {{first_name}}, a reminder of your visit on {{date}} at {{time}}. Reply STOP to opt out.');
insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-000000000009', 'Test Unknown I');
insert into public.appointments (id, business_id, title, status, start_time, end_time, timezone)
  values ('d6770000-0000-0000-0000-0000000000d6', 'd6770000-0000-0000-0000-000000000009', 'D6', 'confirmed', now() + interval '23 hours', now() + interval '24 hours', (select day_tz from zt_tz));
delete from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000d6';
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status)
  values ('d6770000-0000-0000-0000-0000000001d6', 'd6770000-0000-0000-0000-000000000009', 'd6770000-0000-0000-0000-0000000000d6', 'reminder', 'sms', 24, now() - interval '1 hour', 'unknown');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d6', false, null);
reset role;
do $$ begin
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001d6') <> 'cancelled' then
    raise exception 'FAIL D6 another business''s template decided this business''s catch-up';
  end if;
  raise notice 'PASS the catch-up reads only the templates this business could be sent with (TEN-8)';
end $$;
-- D7 and D8 (CodeAnt P2 on #677): another reminder of the same kind still in flight blocks the catch-up, whatever its due
-- time. The replan cancels only pending reminders, so one being sent ('sending', due an hour ago) stays, and one whose
-- answer is also unknown may already have reached the customer: either way the customer may get that text, so the
-- reconciled one is never sent as well
insert into public.message_templates (business_id, industry_id, key, channel, locale, body)
  values (null, null, 'appointment_reminder', 'sms', 'en-US', 'Hi {{first_name}}, a reminder of your {{appointment}} at {{business}} on {{date}} at {{time}}.{{reschedule_line}} Reply STOP to opt out.');
insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-00000000000a', 'Test Unknown J'), ('d6770000-0000-0000-0000-00000000000b', 'Test Unknown K');
insert into public.appointments (id, business_id, title, status, start_time, end_time, timezone) values
  ('d6770000-0000-0000-0000-0000000000d7', 'd6770000-0000-0000-0000-00000000000a', 'D7', 'confirmed', now() + interval '23 hours', now() + interval '24 hours', (select day_tz from zt_tz)),
  ('d6770000-0000-0000-0000-0000000000d8', 'd6770000-0000-0000-0000-00000000000b', 'D8', 'confirmed', now() + interval '23 hours', now() + interval '24 hours', (select day_tz from zt_tz));
delete from public.appointment_reminders where appointment_id in ('d6770000-0000-0000-0000-0000000000d7', 'd6770000-0000-0000-0000-0000000000d8');
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status) values
  ('d6770000-0000-0000-0000-0000000001d7', 'd6770000-0000-0000-0000-00000000000a', 'd6770000-0000-0000-0000-0000000000d7', 'reminder', 'sms', 24, now() - interval '2 hours', 'unknown'),
  ('d6770000-0000-0000-0000-0000000002d7', 'd6770000-0000-0000-0000-00000000000a', 'd6770000-0000-0000-0000-0000000000d7', 'reminder', 'sms', 23.5, now() - interval '1 hour', 'sending'),
  ('d6770000-0000-0000-0000-0000000001d8', 'd6770000-0000-0000-0000-00000000000b', 'd6770000-0000-0000-0000-0000000000d8', 'reminder', 'sms', 24, now() - interval '2 hours', 'unknown'),
  ('d6770000-0000-0000-0000-0000000002d8', 'd6770000-0000-0000-0000-00000000000b', 'd6770000-0000-0000-0000-0000000000d8', 'reminder', 'sms', 23.5, now() - interval '1 hour', 'unknown');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d7', false, null);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000001d8', false, null);
reset role;
do $$ begin
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001d7') <> 'cancelled'
     or (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000002d7') <> 'sending' then
    raise exception 'FAIL D7 a reminder still being sent did not block the catch-up: both texts could go out';
  end if;
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000001d8') <> 'cancelled'
     or (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000002d8') <> 'unknown' then
    raise exception 'FAIL D8 another unknown reminder did not block the catch-up';
  end if;
  raise notice 'PASS another reminder of the same kind in flight (sending or unknown, whatever its due time) blocks the catch-up';
end $$;
-- a reminder whose channel is no longer the one its automation sends with is never sent, whichever path queued it
-- (CodeAnt P2 on #677): the business switched its reminders from texts to email. The claim skips a waiting text
-- reminder (channel_changed), unless the claim's own fallback explains it (the customer can't get email but can get
-- texts); the reconcile never requeues an old text reminder either
-- where it is midday now, like the others: with the default time zone these failed before 7 in the morning in New York
insert into public.businesses (id, name, timezone) values ('d6770000-0000-0000-0000-00000000000c', 'Test Unknown L', (select day_tz from zt_tz)), ('d6770000-0000-0000-0000-00000000000d', 'Test Unknown M', (select day_tz from zt_tz));
insert into public.customers (id, business_id, first_name, phone, email) values
  ('d6770000-0000-0000-0000-0000000003c1', 'd6770000-0000-0000-0000-00000000000c', 'Both', '+15555550161', 'both@example.com'),
  ('d6770000-0000-0000-0000-0000000003c2', 'd6770000-0000-0000-0000-00000000000c', 'Phone only', '+15555550162', null),
  ('d6770000-0000-0000-0000-0000000003d1', 'd6770000-0000-0000-0000-00000000000d', 'Both', '+15555550163', 'both2@example.com');
insert into public.appointments (id, business_id, customer_id, title, status, start_time, end_time, timezone) values
  ('d6770000-0000-0000-0000-0000000000e1', 'd6770000-0000-0000-0000-00000000000c', 'd6770000-0000-0000-0000-0000000003c1', 'L1', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour', (select day_tz from zt_tz)),
  ('d6770000-0000-0000-0000-0000000000e2', 'd6770000-0000-0000-0000-00000000000c', 'd6770000-0000-0000-0000-0000000003c2', 'L2', 'confirmed', now() + interval '3 days', now() + interval '3 days 1 hour', (select day_tz from zt_tz)),
  ('d6770000-0000-0000-0000-0000000000e3', 'd6770000-0000-0000-0000-00000000000d', 'd6770000-0000-0000-0000-0000000003d1', 'M1', 'confirmed', now() + interval '23 hours', now() + interval '24 hours', (select day_tz from zt_tz));
delete from public.appointment_reminders where business_id in ('d6770000-0000-0000-0000-00000000000c', 'd6770000-0000-0000-0000-00000000000d');
insert into public.appointment_reminders (id, business_id, appointment_id, customer_id, kind, channel, hours_before, due_at, status) values
  ('d6770000-0000-0000-0000-0000000004c1', 'd6770000-0000-0000-0000-00000000000c', 'd6770000-0000-0000-0000-0000000000e1', 'd6770000-0000-0000-0000-0000000003c1', 'reminder', 'sms', 47, now() - interval '1 minute', 'pending'),
  ('d6770000-0000-0000-0000-0000000004c2', 'd6770000-0000-0000-0000-00000000000c', 'd6770000-0000-0000-0000-0000000000e2', 'd6770000-0000-0000-0000-0000000003c2', 'reminder', 'sms', 71, now() - interval '1 minute', 'pending'),
  ('d6770000-0000-0000-0000-0000000004d1', 'd6770000-0000-0000-0000-00000000000d', 'd6770000-0000-0000-0000-0000000000e3', 'd6770000-0000-0000-0000-0000000003d1', 'reminder', 'sms', 24, now() - interval '1 hour', 'unknown');
-- the reminders now go by email (set after the rows above, as a business changes it later)
insert into public.automations (business_id, name, trigger_type, status, trigger_config) values
  ('d6770000-0000-0000-0000-00000000000c', 'Reminders', 'appointment_reminder', 'active', '{"channel": "email", "hours_before": [24]}'),
  ('d6770000-0000-0000-0000-00000000000d', 'Reminders', 'appointment_reminder', 'active', '{"channel": "email", "hours_before": [24]}');
update public.appointment_reminders set status = 'pending', due_at = now() - interval '1 minute', error = null
 where id in ('d6770000-0000-0000-0000-0000000004c1', 'd6770000-0000-0000-0000-0000000004c2');   -- as a retry or the stuck-work sweep would
create temp table zt_claimed on commit drop as select public.zella_claim_reminders_enveloped(50, 'sms') as j;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
select public.zella_reminder_reconcile('d6770000-0000-0000-0000-0000000004d1', false, null);
reset role;
do $$ begin
  if (select status || '|' || coalesce(error, '') from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000004c1') <> 'skipped|channel_changed' then
    raise exception 'FAIL a text reminder was claimed after the business switched its reminders to email: %', (select status || '|' || coalesce(error, '') from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000004c1');
  end if;
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000004c2') <> 'sending' then
    raise exception 'FAIL the fallback (no email, a phone) was refused: %', (select status || '|' || coalesce(error, '') from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000004c2');
  end if;
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-0000000004d1') <> 'cancelled'
     or exists (select 1 from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000e3' and channel = 'sms' and status in ('pending', 'sending')) then
    raise exception 'FAIL the reconcile requeued a text reminder after the switch to email';
  end if;
  raise notice 'PASS a reminder on a channel its automation no longer uses is never sent: the claim skips it (channel_changed), the reconcile never requeues it; the claim''s own fallback still goes';
end $$;
-- the skip only ever meets a row a replan already replaced (senior review on #677): switching a business's reminders
-- from texts to email resyncs its bookings, the waiting text reminder is cancelled and an email reminder is planned,
-- so channel_changed never leaves a customer without the reminder
insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-00000000000e', 'Test Unknown N');
insert into public.customers (id, business_id, first_name, phone, email) values ('d6770000-0000-0000-0000-0000000003e1', 'd6770000-0000-0000-0000-00000000000e', 'Both', '+15555550164', 'both3@example.com');
insert into public.automations (id, business_id, name, trigger_type, status, trigger_config) values
  ('d6770000-0000-0000-0000-0000000005e1', 'd6770000-0000-0000-0000-00000000000e', 'Reminders', 'appointment_reminder', 'active', '{"channel": "sms", "hours_before": [24]}');
insert into public.appointments (id, business_id, customer_id, title, status, start_time, end_time) values
  ('d6770000-0000-0000-0000-0000000000f4', 'd6770000-0000-0000-0000-00000000000e', 'd6770000-0000-0000-0000-0000000003e1', 'N1', 'confirmed', now() + interval '3 days', now() + interval '3 days 1 hour');
select public.zella_replace_reminders('d6770000-0000-0000-0000-0000000000f4', false, 'booked');
update public.automations set trigger_config = '{"channel": "email", "hours_before": [24]}' where id = 'd6770000-0000-0000-0000-0000000005e1';
do $$ begin
  if (select string_agg(channel || ':' || status, ',' order by channel) from public.appointment_reminders
       where appointment_id = 'd6770000-0000-0000-0000-0000000000f4' and kind = 'reminder' and status in ('pending', 'sending')) <> 'email:pending'
     or not exists (select 1 from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000f4'
                     and channel = 'sms' and status = 'cancelled' and error = 'settings_changed') then
    raise exception 'FAIL switching to email did not replan the reminders: %', (select string_agg(channel || ':' || status, ',' order by channel) from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000f4');
  end if;
  raise notice 'PASS switching the reminders to email cancels the waiting text reminder and plans an email one';
end $$;
-- the stale check reads the customer of the reminder's own business only (TEN-3; tenant review on #677): a reminder
-- whose customer id points at another business's customer reads nothing of that customer (as if it had no contact):
-- here business P's text reminder points at business O's customer, who has a phone but no email; read, those flags
-- would let the claim's fallback keep the text; unread, the reminder is stale
insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-00000000000f', 'Test Unknown O'), ('d6770000-0000-0000-0000-000000000010', 'Test Unknown P');
insert into public.customers (id, business_id, first_name, phone, email) values ('d6770000-0000-0000-0000-0000000003f1', 'd6770000-0000-0000-0000-00000000000f', 'Other business', '+15555550165', null);
insert into public.automations (business_id, name, trigger_type, status, trigger_config) values
  ('d6770000-0000-0000-0000-000000000010', 'Reminders', 'appointment_reminder', 'active', '{"channel": "email", "hours_before": [24]}');
insert into public.appointments (id, business_id, title, status, start_time, end_time) values
  ('d6770000-0000-0000-0000-0000000000f5', 'd6770000-0000-0000-0000-000000000010', 'P1', 'confirmed', now() + interval '4 days', now() + interval '4 days 1 hour');
-- the write guard (zz_tenant_links) refuses such a link today; it is set aside inside this test's own transaction (rolled
-- back) to stand for a row that got past it, which is the case this defense is for
alter table public.appointment_reminders disable trigger zz_tenant_links;
alter table public.appointment_reminders drop constraint if exists appointment_reminders_customer_id_fkey_same_biz;   -- and the key added since (23 Dec 2026)
insert into public.appointment_reminders (id, business_id, appointment_id, customer_id, kind, channel, hours_before, due_at, status) values
  ('d6770000-0000-0000-0000-0000000004f5', 'd6770000-0000-0000-0000-000000000010', 'd6770000-0000-0000-0000-0000000000f5', 'd6770000-0000-0000-0000-0000000003f1', 'reminder', 'sms', 95, now() + interval '1 day', 'cancelled');
do $$ begin
  if not public.zella_reminder_channel_stale('d6770000-0000-0000-0000-0000000004f5') then
    raise exception 'FAIL the stale check read another business''s customer (its phone kept a text reminder that should have stopped)';
  end if;
  raise notice 'PASS the stale check never reads another business''s customer';
end $$;
alter table public.appointment_reminders enable trigger zz_tenant_links;
-- the operations overview counts unknown reminders, so they are seen (OBS-4)
do $$ begin
  update public.appointment_reminders set status = 'unknown' where id = 'd6770000-0000-0000-0000-000000000102';
  perform set_config('request.jwt.claims', '{"sub":"d6770000-0000-0000-0000-0000000000e1","role":"authenticated","aal":"aal2"}', true);
  if (public.zella_admin_messaging_overview(now() - interval '1 day', now()) #>> '{waiting,reminders_unknown}')::int < 1 then
    raise exception 'FAIL the overview does not count unknown reminders';
  end if;
  raise notice 'PASS the messaging overview counts unknown reminders';
end $$;
do $$ begin
  if has_function_privilege('authenticated', 'public.zella_hold_reminder(uuid,uuid,text,text)', 'execute')
     or has_function_privilege('anon', 'public.zella_hold_reminder(uuid,uuid,text,text)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_hold_reminder(uuid,uuid,text,text)', 'execute') then
    raise exception 'FAIL grants';
  end if;
  raise notice 'PASS server only: never anon or a signed in user';
end $$;
rollback;
