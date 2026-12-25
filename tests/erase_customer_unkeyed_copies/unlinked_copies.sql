-- Zella Voice: the copies made from a call that was not linked to anyone when its caller was erased (#690's rule: such a
-- call goes with the customer) go too: the alerts about its message and its callback, and the event that carries the
-- call's id (D-139 follow up 3, PRV-5). Isolated test database only (QA-1); fake values; everything is rolled back.
begin;
do $$
declare owner_id constant uuid := gen_random_uuid(); biz uuid; c uuid; k uuid; m uuid; b uuid; x text;
begin
  set local session_replication_role = replica;
  insert into public.businesses (name, industry_id, is_active) select 'Unlinked copies test', id, true from public.industries where launch_state = 'launched' order by slug limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'unlinked-copies-' || owner_id || '@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'TARGETSECRET', '+15555550130') returning id into c;
  insert into public.calls (business_id, direction, status, from_number, external_call_id, started_at, ai_handled) values (biz, 'inbound', 'answered', '+15555550130', 'uc-live', now(), true) returning id into k;
  insert into public.call_messages (business_id, call_id, caller_name, message) values (biz, k, 'TARGETSECRET', 'TARGETSECRET words') returning id into m;
  insert into public.callbacks (business_id, call_id, reason, status, contact_number, summary) values (biz, k, 'requested', 'new', '+15555550130', 'TARGETSECRET') returning id into b;
  insert into public.staff_notifications (business_id, kind, title, body, entity_id) values (biz, 'message', 'TARGETSECRET left a message', 'TARGETSECRET words', m), (biz, 'callback', 'Call TARGETSECRET', null, b);
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload) values (biz, 'call.started', 'vapi', 'uc-event', jsonb_build_object('call_id', k, 'text', 'TARGETSECRET'));
  set local session_replication_role = origin;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  if public.zella_erase_customer(biz, c) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
  select string_agg(t.what, ', ') into x from (
    select 'alert' as what from public.staff_notifications s where s.business_id = biz and to_jsonb(s)::text ~ 'TARGETSECRET'
    union all select 'event' from public.automation_events e where e.business_id = biz and to_jsonb(e)::text ~ 'TARGETSECRET'
    union all select 'message' from public.call_messages s where s.business_id = biz and to_jsonb(s)::text ~ 'TARGETSECRET') t;
  if x is not null then raise exception 'TEST_FAIL: copies of an unlinked call kept: %', x; end if;
end $$;
rollback;
