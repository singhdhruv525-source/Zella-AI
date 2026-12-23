-- sql/zella_staff_sms_dry_run.sql: text alerts to a business's team. With the switch off, each due alert is recorded
-- as a dry run with a reason, never left pending to expire (ARC-8, AUT-4). With it on, alerts are queued as today and
-- the 5 per business per hour cap is unchanged. An emergency is never marked for a text (owner, 4 Dec 2026: email and
-- the in-app pop-up only). Two businesses (TEN-7). Test rows and fake numbers only; everything is rolled back.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email) values
  ('e5000000-0000-0000-0000-00000000000a', 'owner-a@example.com'), ('e5000000-0000-0000-0000-00000000000b', 'owner-b@example.com');
insert into public.profiles (id, phone) values
  ('e5000000-0000-0000-0000-00000000000a', '+15555550101'), ('e5000000-0000-0000-0000-00000000000b', '+15555550102')
  on conflict (id) do update set phone = excluded.phone;
insert into public.businesses (id, name) values ('e6000000-0000-0000-0000-00000000000a', 'Texts A'), ('e6000000-0000-0000-0000-00000000000b', 'Texts B');
insert into public.business_members (business_id, user_id, role, status, sms_alerts) values
  ('e6000000-0000-0000-0000-00000000000a', 'e5000000-0000-0000-0000-00000000000a', 'owner', 'active', true),
  ('e6000000-0000-0000-0000-00000000000b', 'e5000000-0000-0000-0000-00000000000b', 'owner', 'active', true);
-- the sender number as an owner's save writes it: today nothing else may change it (zella_sender_setting_guard, tests/sender_setting_rules)
set local zella.sender_setting = 'on';
insert into public.platform_settings (key, value) values ('sms_live', 'false'), ('sms_from_number', '"+15555550100"')
  on conflict (key) do update set value = excluded.value;

do $$
declare
  A constant uuid := 'e6000000-0000-0000-0000-00000000000a'; B constant uuid := 'e6000000-0000-0000-0000-00000000000b';
  r jsonb; v_id uuid; v_id2 uuid; v_id3 uuid; n integer;
begin
  -- 1. switch off: the alert is recorded as a dry run with the reason, nothing is queued or sent
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'transfer_failures', 'urgent', 'Transfer failed') returning id into v_id;
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id) = 'dry_run:sms_live_off',
    'switch off at creation: ' || (select coalesce(sms_status, 'null') || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id);
  r := public.zella_claim_staff_sms(10);
  assert r = '[]'::jsonb, 'switch off: the claim handed out texts ' || r::text;
  assert (select count(*) from public.sms_messages where business_id in (A, B)) = 0, 'switch off: a text was queued';

  -- an alert marked while the switch was on, still waiting when it is turned off: the claim records the dry run
  update public.platform_settings set value = 'true' where key = 'sms_live';
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'transfer_failures', 'urgent', 'Transfer failed again') returning id into v_id2;
  assert (select sms_status from public.staff_notifications where id = v_id2) = 'pending', 'switch on: not marked pending';
  update public.platform_settings set value = 'false' where key = 'sms_live';
  r := public.zella_claim_staff_sms(10);
  assert r = '[]'::jsonb, 'switched off after marking: texts handed out ' || r::text;
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id2) = 'dry_run:sms_live_off',
    'switched off after marking: ' || (select coalesce(sms_status, 'null') || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id2);
  assert (select count(*) from public.sms_messages where business_id in (A, B)) = 0, 'switched off after marking: a text was queued';

  -- the same through the real path: no worker is woken while the switch is off, so the dispatcher (the database's
  -- every minute job) records the waiting alert as a dry run itself, and never wakes the Staff Texts workflow
  update public.platform_settings set value = 'true' where key = 'sms_live';
  insert into public.staff_notifications (business_id, kind, severity, title) values (B, 'transfer_failures', 'urgent', 'Waiting at switch off') returning id into v_id3;
  assert (select sms_status from public.staff_notifications where id = v_id3) = 'pending', 'dispatcher case: not marked pending';
  update public.platform_settings set value = 'false' where key = 'sms_live';
  perform public.zella_dispatch_n8n();
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id3) = 'dry_run:sms_live_off',
    'dispatcher with the switch off: ' || (select coalesce(sms_status, 'null') || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id3);
  assert (select count(*) from public.sms_messages where business_id in (A, B)) = 0, 'dispatcher with the switch off: a text was queued';
  assert not exists (select 1 from public.n8n_dispatch_state where workflow = 'staff-sms' and last_triggered_at is not null), 'dispatcher woke Staff Texts while off';

  -- no sender number: also a dry run, with its own reason
  update public.platform_settings set value = 'true' where key = 'sms_live';
  update public.platform_settings set value = '""' where key = 'sms_from_number';
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'transfer_failures', 'urgent', 'No sender') returning id into v_id;
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id) = 'dry_run:no_sender', 'no sender';
  update public.platform_settings set value = '"+15555550100"' where key = 'sms_from_number';

  -- 2. switch on: queued as today, from the Zella Voice platform number, to the owner who opted in
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'transfer_failures', 'urgent', 'Live one') returning id into v_id;
  assert (select sms_status from public.staff_notifications where id = v_id) = 'pending', 'switch on: pending';
  r := public.zella_claim_staff_sms(10);
  assert jsonb_array_length(r) = 1 and r -> 0 ->> 'to' = '+15555550101' and r -> 0 ->> 'from' = '+15555550100', 'switch on: ' || r::text;
  assert (select sms_status from public.staff_notifications where id = v_id) = 'done', 'switch on: not done';
  assert (select count(*) from public.sms_messages where business_id = A and status = 'queued' and metadata ->> 'staff_alert' = 'true') = 1, 'switch on: not queued once';
  r := public.zella_claim_staff_sms(10);
  assert r = '[]'::jsonb and (select count(*) from public.sms_messages where business_id = A) = 1, 'a second claim queued again';

  -- 3. the cap is unchanged: with 5 staff alert texts in the last hour, A's next alert is skipped (with a reason) ...
  insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, metadata)
  select A, 'outbound', 'queued', '+15555550100', '+15555550101', 'Earlier alert', jsonb_build_object('staff_alert', 'true', 'dedupe_key', 'cap-test-' || g)
    from generate_series(1, 4) g;
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'transfer_failures', 'urgent', 'Over the cap') returning id into v_id;
  -- 4. ... and B, the other business, is unaffected: its alert is queued in the same claim
  insert into public.staff_notifications (business_id, kind, severity, title) values (B, 'transfer_failures', 'urgent', 'B alert') returning id into v_id2;
  r := public.zella_claim_staff_sms(10);
  assert jsonb_array_length(r) = 1 and r -> 0 ->> 'to' = '+15555550102', 'cap or other business: ' || r::text;
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id) = 'skipped:hourly_limit', 'A over the cap';
  assert (select sms_status from public.staff_notifications where id = v_id2) = 'done', 'B not done';
  assert (select count(*) from public.sms_messages where business_id = A) = 5, 'A got a sixth text';

  -- B's alert is never recorded by A's switch-off or cap path: with the switch off, only due rows change, each of its
  -- own business, and a done row stays done
  update public.platform_settings set value = 'false' where key = 'sms_live';
  perform public.zella_claim_staff_sms(10);
  assert (select sms_status from public.staff_notifications where id = v_id2) = 'done', 'switch off changed a done row';

  -- 5. an emergency is never marked for a text, with the switch on or off, and also when an automation asks for text
  update public.platform_settings set value = 'true' where key = 'sms_live';
  perform public.zella_notify_owners(A, 'emergency_call', 'Emergency call', 'A caller: test', 'urgent', 'calls');
  assert (select count(*) from public.staff_notifications where business_id = A and kind = 'emergency_call') >= 1, 'no emergency notification';
  assert not exists (select 1 from public.staff_notifications where business_id = A and kind = 'emergency_call' and sms_status is not null), 'emergency marked for a text (on)';
  perform set_config('zella.notify_via', 'sms', true);
  insert into public.staff_notifications (business_id, kind, severity, title) values (B, 'emergency_call', 'urgent', 'Emergency call') returning id into v_id;
  perform set_config('zella.notify_via', '', true);
  assert (select sms_status from public.staff_notifications where id = v_id) is null, 'emergency marked for a text (via sms)';
  n := (select count(*) from public.sms_messages where business_id in (A, B));
  r := public.zella_claim_staff_sms(10);
  assert r = '[]'::jsonb and (select count(*) from public.sms_messages where business_id in (A, B)) = n, 'an emergency was texted ' || r::text;
  update public.platform_settings set value = 'false' where key = 'sms_live';
  perform public.zella_notify_owners(B, 'emergency_call', 'Emergency call', 'A caller: test', 'urgent', 'calls');
  assert not exists (select 1 from public.staff_notifications where kind = 'emergency_call' and business_id in (A, B) and sms_status is not null), 'emergency marked (off)';

  -- an emergency already waiting from before this file (marked pending) is skipped with a reason, never texted
  update public.platform_settings set value = 'true' where key = 'sms_live';
  update public.staff_notifications set sms_status = 'pending' where id = v_id;
  r := public.zella_claim_staff_sms(10);
  assert r = '[]'::jsonb, 'an old emergency was texted ' || r::text;
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id) = 'skipped:emergency_not_texted', 'old emergency';

  -- ... also while texting is off: the old emergency is skipped as an emergency, never recorded as a dry run, and an
  -- ordinary alert waiting beside it is still a dry run (claim and dispatcher)
  update public.staff_notifications set sms_status = 'pending', sms_reason = null where id = v_id;
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'transfer_failures', 'urgent', 'Beside the emergency') returning id into v_id2;
  assert (select sms_status from public.staff_notifications where id = v_id2) = 'pending', 'ordinary alert beside the emergency: not pending';
  update public.platform_settings set value = 'false' where key = 'sms_live';
  r := public.zella_claim_staff_sms(10);
  assert r = '[]'::jsonb, 'switch off: an old emergency was handed out ' || r::text;
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id) = 'skipped:emergency_not_texted',
    'old emergency, switch off: ' || (select coalesce(sms_status, 'null') || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id);
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id2) = 'dry_run:sms_live_off', 'ordinary alert beside the emergency, switch off';
  update public.staff_notifications set sms_status = 'pending', sms_reason = null where id in (v_id, v_id2);
  perform public.zella_dispatch_n8n();
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id) = 'skipped:emergency_not_texted', 'old emergency, switch off, dispatcher';
  assert (select sms_status || ':' || coalesce(sms_reason, '-') from public.staff_notifications where id = v_id2) = 'dry_run:sms_live_off', 'ordinary alert, switch off, dispatcher';
  assert (select count(*) from public.sms_messages where business_id in (A, B)) = n, 'switch off: a text was queued for an old emergency';
  update public.platform_settings set value = 'true' where key = 'sms_live';

  -- 6. other alerts keep today's rules: an info notice is not marked for a text
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'customer_reply', 'info', 'Info') returning id into v_id;
  assert (select sms_status from public.staff_notifications where id = v_id) is null, 'info marked';

  -- a failure while recording dry runs raises one grouped alert and never stops the dispatcher (AUT-5, REL-3)
  update public.platform_settings set value = 'false' where key = 'sms_live';
  alter table public.staff_notifications add constraint ztest_no_dry_run check (sms_status is distinct from 'dry_run') not valid;
  update public.staff_notifications set sms_status = 'pending', sms_reason = null where id = v_id2;
  r := public.zella_dispatch_n8n();
  assert r is not null, 'the dispatcher stopped';
  assert (select sms_status from public.staff_notifications where id = v_id2) = 'pending', 'failed recording changed the row';
  assert exists (select 1 from public.platform_alerts where kind = 'scheduler_failed' and dedupe_key = 'staff_sms_dry_run' and status = 'open'),
    'no alert for the failed recording';
  alter table public.staff_notifications drop constraint ztest_no_dry_run;
  update public.platform_settings set value = 'true' where key = 'sms_live';

  -- server only
  assert not has_function_privilege('authenticated', 'public.zella_claim_staff_sms(integer)', 'execute'), 'claim callable by members';
  assert not has_function_privilege('authenticated', 'public.zella_staff_sms_off_reason()', 'execute'), 'reason callable by members';
  assert not has_function_privilege('anon', 'public.zella_staff_sms_off_reason()', 'execute'), 'reason callable by anon';
  raise notice 'PASS staff text alerts: switch off dry run, switch on queued, cap, other business, emergencies never texted';
end $$;
rollback;
