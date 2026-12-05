-- sql/zella_emergency_alert_email.sql: an emergency reaches the business's owners and admins by email from Zella Voice,
-- always (owner, 4 Dec 2026: nobody can turn it off), through the existing queue and the email live switch, once per
-- person by key, with the call it is about and the time on the business's clock (DB-10), and no caller details
-- (PRV-3, COM-5). The call view reads the real outbox state. Two businesses (TEN-7). Test rows and fake addresses
-- only; everything is rolled back. Nothing is sent.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email) values
  ('e7000000-0000-0000-0000-0000000000a1', 'owner-a@example.com'), ('e7000000-0000-0000-0000-0000000000a2', 'admin-a@example.com'),
  ('e7000000-0000-0000-0000-0000000000a3', 'staff-a@example.com'), ('e7000000-0000-0000-0000-0000000000b1', 'owner-b@example.com');
insert into public.businesses (id, name, timezone) values
  ('e8000000-0000-0000-0000-00000000000a', 'Emergency A', 'America/Chicago'), ('e8000000-0000-0000-0000-00000000000b', 'Emergency B', 'America/Denver');
insert into public.business_members (business_id, user_id, role, status, sms_alerts) values
  ('e8000000-0000-0000-0000-00000000000a', 'e7000000-0000-0000-0000-0000000000a1', 'owner', 'active', false),
  ('e8000000-0000-0000-0000-00000000000a', 'e7000000-0000-0000-0000-0000000000a2', 'admin', 'active', false),
  ('e8000000-0000-0000-0000-00000000000a', 'e7000000-0000-0000-0000-0000000000a3', 'staff', 'active', false),
  ('e8000000-0000-0000-0000-00000000000b', 'e7000000-0000-0000-0000-0000000000b1', 'owner', 'active', false);
insert into public.ai_agents (id, business_id, name, agent_type, is_default) values
  ('e9000000-0000-0000-0000-00000000000a', 'e8000000-0000-0000-0000-00000000000a', 'Receptionist', 'receptionist', true),
  ('e9000000-0000-0000-0000-00000000000b', 'e8000000-0000-0000-0000-00000000000b', 'Receptionist', 'receptionist', true);
insert into public.ai_agent_configs (agent_id, business_id, business_context, escalation_rules) values
  ('e9000000-0000-0000-0000-00000000000a', 'e8000000-0000-0000-0000-00000000000a', '{}', '{}'),
  ('e9000000-0000-0000-0000-00000000000b', 'e8000000-0000-0000-0000-00000000000b', '{}', '{}');
-- both people of A turned the emergency email off, by kind and by email code: it is still sent
insert into public.notification_preferences (business_id, user_id, notification_type, email_enabled) values
  ('e8000000-0000-0000-0000-00000000000a', 'e7000000-0000-0000-0000-0000000000a1', 'emergency_call', false),
  ('e8000000-0000-0000-0000-00000000000a', 'e7000000-0000-0000-0000-0000000000a1', 'email:N2', false),
  ('e8000000-0000-0000-0000-00000000000a', 'e7000000-0000-0000-0000-0000000000a2', 'emergency_call', false),
  -- an optional email turned off still isn't sent
  ('e8000000-0000-0000-0000-00000000000a', 'e7000000-0000-0000-0000-0000000000a1', 'task_overdue', false);
insert into public.platform_settings (key, value) values ('email_live', 'false') on conflict (key) do update set value = excluded.value;
-- only this test's rows go through the claim
update public.staff_notifications set delivery_status = 'skipped' where delivery_status in ('pending', 'sending');

do $$
declare
  A constant uuid := 'e8000000-0000-0000-0000-00000000000a'; B constant uuid := 'e8000000-0000-0000-0000-00000000000b';
  r jsonb; v_call uuid; v_note uuid; v_items jsonb; it jsonb; n_sms integer; v_state jsonb; v_q uuid; v_q2 uuid;
begin
  n_sms := (select count(*) from public.sms_messages);
  -- an emergency on a call of A, at a fixed moment: 14:05 UTC is 8:05 AM in Chicago on Dec 4, 2026
  r := public.zella_ai_voice('zt-em-a1', A, 'emergency', '{"phone": "+15555550131", "caller_number": "+15555550131", "summary": "Water pouring through the ceiling", "name": "Taylor Brooks"}');
  assert r ->> 'status' in ('alerted', 'transfer'), 'emergency: ' || r::text;
  v_call := (select id from public.calls where external_call_id = 'zt-em-a1' and business_id = A);
  select id into v_note from public.staff_notifications where business_id = A and kind = 'emergency_call';
  assert (select entity_id from public.staff_notifications where id = v_note) = v_call, 'the emergency notification does not name its call';
  update public.staff_notifications set created_at = '2026-12-04 14:05:00+00' where id = v_note;
  -- an optional notification for A that A's owner turned off
  insert into public.staff_notifications (business_id, kind, severity, title) values (A, 'task_overdue', 'warning', 'A task is late');

  -- the cutover: a worker of the version before this file queued the owner's copy as N1 and stopped before finishing
  -- the notification; the claim then names N1 for the owner, so the new worker re-uses that key (no second email)
  perform public.zella_queue_platform_email(A, 'N1', 'email:N1:' || v_note || ':e7000000-0000-0000-0000-0000000000a1', 'owner-a@example.com',
            'A caller needs a person now', '<p>A caller needs a person now</p>', 'A caller needs a person now', true, 'e7000000-0000-0000-0000-0000000000a1');
  v_items := public.zella_claim_notification_emails(20);
  -- exactly one email per owner and admin of A for the emergency; never staff, never B's people
  assert (select count(*) from jsonb_array_elements(v_items) x where x ->> 'kind' = 'emergency_call') = 2, 'recipients: ' || v_items::text;
  assert (select string_agg(x ->> 'to', ',' order by x ->> 'to') from jsonb_array_elements(v_items) x where x ->> 'kind' = 'emergency_call')
         = 'admin-a@example.com,owner-a@example.com', 'who: ' || v_items::text;
  assert (select string_agg((x ->> 'to') || '=' || (x ->> 'email_code'), ',' order by x ->> 'to') from jsonb_array_elements(v_items) x where x ->> 'kind' = 'emergency_call')
         = 'admin-a@example.com=N2,owner-a@example.com=N1', 'email codes: ' || v_items::text;
  assert (select count(*) from jsonb_array_elements(v_items) x where x ->> 'kind' = 'task_overdue' and x ? 'email_code') = 0, 'other notifications changed shape';
  for it in select x from jsonb_array_elements(v_items) x where x ->> 'kind' = 'emergency_call' loop
    assert it ->> 'call_id' = v_call::text, 'no call id: ' || it::text;
    assert it ->> 'reported_at' = 'Dec 4, 2026 at 8:05 AM, Chicago time', 'time not on the business''s clock: ' || (it ->> 'reported_at');
    assert it ->> 'business_id' = A::text, 'business';
  end loop;
  -- the optional email the owner turned off is still not sent to the owner (only to the admin)
  assert (select string_agg(x ->> 'to', ',') from jsonb_array_elements(v_items) x where x ->> 'kind' = 'task_overdue') = 'admin-a@example.com', 'optional: ' || v_items::text;

  -- the worker queues each one as N2, mandatory, keyed per notification and person; with email off it becomes a dry run
  for it in select x from jsonb_array_elements(v_items) x where x ->> 'kind' = 'emergency_call' loop
    v_q := public.zella_queue_platform_email(A, it ->> 'email_code', 'email:' || (it ->> 'email_code') || ':' || v_note || ':' || (it ->> 'user_id'), it ->> 'to', 'Emergency reported on a call',
             '<p>Emergency reported on a call</p>', 'Emergency reported on a call', true, (it ->> 'user_id')::uuid);
  end loop;
  perform public.zella_finish_owner_email(v_note, 'sent', 'queued in the platform outbox');
  assert (select count(*) from public.platform_emails where business_id = A and dedupe_key ~ ('^email:N[12]:' || v_note || ':') and status = 'queued') = 2, 'not one copy each (a turned off preference stopped it, or the cutover queued twice?)';
  -- a retry queues nothing new
  v_q2 := public.zella_queue_platform_email(A, 'N2', 'email:N2:' || v_note || ':e7000000-0000-0000-0000-0000000000a2', 'admin-a@example.com', 'Emergency reported on a call',
            '<p>Emergency reported on a call</p>', 'Emergency reported on a call', true, 'e7000000-0000-0000-0000-0000000000a2');
  assert (select count(*) from public.platform_emails where business_id = A and dedupe_key ~ '^email:N[12]:') = 2, 'a retry queued a duplicate';
  assert (select count(*) from jsonb_array_elements(public.zella_claim_notification_emails(20)) x where x ->> 'kind' = 'emergency_call') = 0, 'claimed twice';
  perform public.zella_claim_platform_emails(20);
  assert (select count(*) from public.platform_emails where business_id = A and dedupe_key ~ '^email:N[12]:' and status = 'dry_run') = 2, 'switch off: not recorded as a dry run';
  -- no text message on the email path
  assert (select count(*) from public.sms_messages) = n_sms, 'the email path queued a text';
  -- B is unaffected
  assert not exists (select 1 from public.platform_emails where business_id = B), 'B got an email';
  assert not exists (select 1 from public.staff_notifications where business_id = B), 'B got a notification';

  -- the call view: a member of A reads the real outbox state; B's owner and anonymous callers are refused
  perform set_config('request.jwt.claims', '{"sub":"e7000000-0000-0000-0000-0000000000a3","role":"authenticated"}', true);
  perform set_config('request.jwt.claim.sub', 'e7000000-0000-0000-0000-0000000000a3', true);
  v_state := public.zella_call_alert_email(v_call);
  assert v_state ->> 'alerted' = 'true' and (v_state -> 'emails' ->> 'dry_run')::int = 2 and (v_state -> 'emails' ->> 'sent')::int = 0
         and (v_state ->> 'people')::int = 2, 'state: ' || v_state::text;
  assert v_state::text !~ '@example\.com' and v_state::text !~ 'Taylor' and v_state::text !~ 'ceiling', 'the state carries addresses or caller details: ' || v_state::text;
  perform set_config('request.jwt.claim.sub', 'e7000000-0000-0000-0000-0000000000b1', true);
  begin
    perform public.zella_call_alert_email(v_call);
    assert false, 'B''s owner read A''s call';
  exception when others then
    assert sqlerrm = 'NOT_ALLOWED', 'B: ' || sqlerrm;
  end;
  perform set_config('request.jwt.claim.sub', '', true);
  begin
    perform public.zella_call_alert_email(v_call);
    assert false, 'anonymous read A''s call';
  exception when others then
    assert sqlerrm = 'NOT_ALLOWED', 'anon: ' || sqlerrm;
  end;
  perform set_config('request.jwt.claim.sub', 'e7000000-0000-0000-0000-0000000000a1', true);
  -- once sent, the view says so; a call that wasn't an emergency says nothing was sent
  update public.platform_emails set status = 'sent', sent_at = '2026-12-04 14:06:00+00' where business_id = A and dedupe_key ~ '^email:N[12]:';
  v_state := public.zella_call_alert_email(v_call);
  assert (v_state -> 'emails' ->> 'sent')::int = 2 and v_state ->> 'last_sent_at' is not null, 'sent: ' || v_state::text;
  insert into public.calls (business_id, direction, status, external_call_id) values (A, 'inbound', 'answered', 'zt-plain-a') returning id into v_q;
  assert public.zella_call_alert_email(v_q) ->> 'alerted' = 'false', 'a plain call says alerted';
  perform set_config('request.jwt.claim.sub', '', true);

  -- server only / members only
  assert not has_function_privilege('anon', 'public.zella_call_alert_email(uuid)', 'execute'), 'anon may read the alert state';
  assert has_function_privilege('authenticated', 'public.zella_call_alert_email(uuid)', 'execute'), 'members can''t read the alert state';
  assert not has_function_privilege('authenticated', 'public.zella_emergency_email_facts(uuid,uuid,timestamptz,uuid,uuid)', 'execute'), 'facts callable by members';
  raise notice 'PASS emergency alert email: one per owner and admin, always sent, call and local time, dry run, no duplicate, no text, B unaffected, call view state';
end $$;
rollback;
