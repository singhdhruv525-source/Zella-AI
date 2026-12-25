-- Zella Voice: erasing a customer also redacts the copies of them in tables with no customer key, where a row carries
-- one of the customer's ids (D-139 follow up 3, PRV-5): staff_notifications, notifications, automation_events and
-- their workflow_executions, meta_events (by the customer's Meta sender id), usage_processing_issues (by call) and
-- audit_logs (who did what and when kept; values replaced). Isolated test database only (QA-1); fake values.
begin;
create temporary table fx (tbl text, id uuid, who text, tied boolean) on commit drop;

create function pg_temp.make(biz uuid, cust uuid, actor uuid, who text, m text, phone text) returns void language plpgsql as $$
declare call_id uuid; x uuid; ev uuid; psid text := m || '-psid';
begin
  insert into public.calls (business_id, customer_id, direction, status, from_number, external_call_id) values (biz, cust, 'inbound', 'completed', phone, 'ext-' || who) returning id into call_id;
  insert into public.meta_contacts (business_id, channel, external_id, display_name, customer_id) values (biz, 'messenger', psid, m, cust);
  insert into public.staff_notifications (business_id, kind, title, body, entity_id, delivery_status) values (biz, 'missed_call', 'Missed call from ' || m, m || ' called', call_id, 'pending') returning id into x;
  insert into fx values ('staff_notifications', x, who, true);
  -- the staff text copy zella_claim_staff_sms queued for that alert (no customer id; tied by its dedupe key)
  insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, metadata)
    values (biz, 'outbound', 'queued', '+15555550190', '+15555550191', 'Zella Voice: Missed call from ' || m || '. ' || m || ' called',
            jsonb_build_object('dedupe_key', 'staffsms:' || x || ':' || coalesce(actor::text, 'owner'), 'staff_alert', 'true')) returning id into x;
  insert into fx values ('sms_messages', x, who, true);
  insert into public.staff_notifications (business_id, kind, title, body, entity_id) values (biz, 'customer', m || ' updated', m || ' changed', cust) returning id into x;
  insert into fx values ('staff_notifications', x, who, true);
  insert into public.notifications (business_id, type, title, message, action_url, metadata) values (biz, 'call', 'Call from ' || m, m, '/calls/' || call_id, '{}') returning id into x;
  insert into fx values ('notifications', x, who, true);
  insert into public.notifications (business_id, type, title, message, metadata) values (biz, 'customer', 'New ' || m, m, jsonb_build_object('customer_id', cust, 'phone', phone)) returning id into x;
  insert into fx values ('notifications', x, who, true);
  -- an id nested deeper in the metadata
  insert into public.notifications (business_id, type, title, message, metadata) values (biz, 'call', 'Nested ' || m, m, jsonb_build_object('call', jsonb_build_object('call_id', call_id, 'text', m || ' nested'))) returning id into x;
  insert into fx values ('notifications', x, who, true);
  -- metadata that is not an object: never tied, and it must not stop the erasure
  insert into public.notifications (business_id, type, title, message, metadata) values (biz, 'system', 'List ' || m, m, jsonb_build_array('a', 'b')) returning id into x;
  insert into fx values ('notifications', x, who, false);
  insert into public.notifications (business_id, type, title, message, metadata) values (biz, 'system', 'Scalar ' || m, m, to_jsonb('plain'::text)) returning id into x;
  insert into fx values ('notifications', x, who, false);
  -- an event a worker claimed and left in processing: it must never be reclaimed and run after the erasure
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload, status, claimed_at)
    values (biz, 'sms.received', 'telnyx', 'evt-processing-' || who, jsonb_build_object('customer_id', cust, 'text', m || ' in flight'), 'processing', now() - interval '1 hour') returning id into x;
  insert into fx values ('automation_events', x, who, true);
  -- an event whose customer id is nested
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload)
    values (biz, 'form.submitted', 'website', 'evt-nested-' || who, jsonb_build_object('data', jsonb_build_object('customer_id', cust, 'text', m || ' form'))) returning id into x;
  insert into fx values ('automation_events', x, who, true);
  -- the customer's id under another spelling, in a list, and in a notification's list (CodeAnt on #696)
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload)
    values (biz, 'form.submitted', 'website', 'evt-camel-' || who, jsonb_build_object('data', jsonb_build_object('customerId', cust, 'text', m || ' camel'))) returning id into x;
  insert into fx values ('automation_events', x, who, true);
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload)
    values (biz, 'list.sent', 'website', 'evt-list-' || who, jsonb_build_object('customers', jsonb_build_array(cust), 'text', m || ' list')) returning id into x;
  insert into fx values ('automation_events', x, who, true);
  insert into public.notifications (business_id, type, title, message, metadata) values (biz, 'system', 'Listed ' || m, m, jsonb_build_object('ids', jsonb_build_array(cust), 'text', m)) returning id into x;
  insert into fx values ('notifications', x, who, true);
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload, status)
    values (biz, 'sms.received', 'telnyx', 'evt-sms-' || who, jsonb_build_object('customer_id', cust, 'from', phone, 'text', m || ' hello', 'status', 'received'), 'received') returning id into ev;
  insert into fx values ('automation_events', ev, who, true);
  -- the step it stopped at and the provider references are whatever the workflow wrote (zella_finish_execution takes
  -- them as given), so they can carry the customer's words or number too (review of 25 Dec 2026)
  insert into public.workflow_executions (business_id, workflow_key, event_id, status, steps, error_message, current_step, provider_refs)
    values (biz, 'sms_reply', ev, 'succeeded', jsonb_build_array(jsonb_build_object('step', 'reply', 'text', m || ' reply', 'to', phone)), m || ' failed once',
            'reply to ' || m, jsonb_build_object('sms', m || '-ref', 'telnyx', jsonb_build_object('to', phone, 'message_id', 'mid-' || who))) returning id into x;
  insert into fx values ('workflow_executions', x, who, true);
  insert into public.meta_events (event_key, kind, page_id, business_id, payload, status)
    values ('msg:' || who, 'message', 'page-1', biz, jsonb_build_object('channel', 'messenger', 'sender_id', psid, 'text', m || ' dm', 'message_id', 'mid-' || who), 'pending') returning id into x;
  insert into fx values ('meta_events', x, who, true);
  insert into public.usage_processing_issues (business_id, call_id, kind, detail, last_error) values (biz, call_id, 'processing_failed', jsonb_build_object('from_number', phone, 'call_id', call_id), m || ' error') returning id into x;
  insert into fx values ('usage_processing_issues', x, who, true);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (biz, actor, 'customer.updated', 'customer', cust, jsonb_build_object('first_name', m, 'phone', phone, 'status', 'active', 'action', m || ' asked'), jsonb_build_object('first_name', m || ' Jr', 'status', 'active', 'updated_at', '2026-12-01T10:00:00Z', 'vip', true))
    returning id into x;
  insert into fx values ('audit_logs', x, who, true);
  -- an action through a customer link: no member, the customer's own address and browser
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data, ip_address, user_agent)
    values (biz, null, 'customer.link_used', 'customer', cust, jsonb_build_object('confirmed', true), '198.51.100.7', m || ' browser')
    returning id into x;
  insert into fx values ('audit_logs', x, who, true);
  -- not tied by any id: an event carrying only the number stays as it is (listed as a follow up, never guessed)
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload)
    values (biz, 'sms.received', 'telnyx', 'evt-untied-' || who, jsonb_build_object('from', phone, 'text', m || ' untied')) returning id into x;
  insert into fx values ('automation_events', x, who, false);
end $$;

do $$
declare owner_id constant uuid := gen_random_uuid(); staff_id constant uuid := gen_random_uuid(); biz uuid; other_biz uuid; target uuid; neighbour uuid; elsewhere uuid;
begin
  set local session_replication_role = replica;
  insert into public.businesses (name, industry_id, is_active) select 'Unkeyed copies test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active) select 'Unkeyed copies other', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into other_biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'owner@example.com', now()), (staff_id, 'staff@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active'), (biz, staff_id, 'staff', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'TARGETSECRET', '+15555550100') returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'NEIGHBOURSECRET', '+15555550101') returning id into neighbour;
  insert into public.customers (business_id, first_name, phone) values (other_biz, 'OTHERSECRET', '+15555550102') returning id into elsewhere;
  perform pg_temp.make(biz, target, staff_id, 'target', 'TARGETSECRET', '+15555550100');
  perform pg_temp.make(biz, neighbour, staff_id, 'neighbour', 'NEIGHBOURSECRET', '+15555550101');
  perform pg_temp.make(other_biz, elsewhere, null, 'other', 'OTHERSECRET', '+15555550102');
  set local session_replication_role = origin;
  perform set_config('zer.biz', biz::text, true); perform set_config('zer.target', target::text, true); perform set_config('zer.elsewhere', elsewhere::text, true);
  perform set_config('zer.owner', owner_id::text, true); perform set_config('zer.staff', staff_id::text, true);
end $$;

create temporary table before_rows on commit drop as select fx.*, null::jsonb as row_json from fx;
do $$
declare f record; r jsonb;
begin
  for f in select * from fx loop
    execute format('select to_jsonb(t) from public.%I t where id = $1', f.tbl) into r using f.id;
    update before_rows set row_json = r where tbl = f.tbl and id = f.id;
  end loop;
end $$;

do $$
declare biz uuid := current_setting('zer.biz')::uuid; target uuid := current_setting('zer.target')::uuid;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', current_setting('zer.staff'), 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, target);
    raise exception 'TEST_FAIL: staff erased a customer';
  exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', current_setting('zer.owner'), 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, current_setting('zer.elsewhere')::uuid);
    raise exception 'TEST_FAIL: an owner erased another business''s customer';
  exception when others then if sqlerrm <> 'NOT_FOUND' then raise; end if;
  end;
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
end $$;

do $$
declare f record; r jsonb; leaks text := '';
begin
  for f in select * from before_rows loop
    execute format('select to_jsonb(t) from public.%I t where id = $1', f.tbl) into r using f.id;
    if f.who <> 'target' or not f.tied then
      if r is distinct from f.row_json then raise exception 'TEST_FAIL: % row (%; tied %) changed: % -> %', f.tbl, f.who, f.tied, f.row_json, r; end if;
    elsif r::text ~ '(TARGETSECRET|5555550100)' then
      leaks := leaks || f.tbl || ': ' || r::text || E'\n';
    end if;
  end loop;
  if leaks <> '' then raise exception E'TEST_FAIL: personal data left after erasure:\n%', leaks; end if;
end $$;

-- what stays: who did what and when; ids, statuses, kinds; nothing pending is sent or processed with the erased words
do $$
declare target uuid := current_setting('zer.target')::uuid; a record;
begin
  select * into a from public.audit_logs l join before_rows b on b.id = l.id where b.who = 'target' and b.tbl = 'audit_logs' and l.action = 'customer.updated';
  if a.user_id::text <> current_setting('zer.staff') or a.action <> 'customer.updated' or a.entity_id <> target
     or a.created_at <> (a.row_json ->> 'created_at')::timestamptz
     or a.old_data <> '{"first_name": "[removed]", "phone": "[removed]", "status": "[removed]", "action": "[removed]"}'::jsonb
     or a.new_data <> '{"first_name": "[removed]", "status": "[removed]", "updated_at": "2026-12-01T10:00:00Z", "vip": "[removed]"}'::jsonb then
    raise exception 'TEST_FAIL: the audit record lost who did what and when, or kept a value: % %', a.old_data, a.new_data;
  end if;
  if exists (select 1 from public.staff_notifications s join before_rows b on b.id = s.id where b.who = 'target' and s.delivery_status = 'pending')
     or exists (select 1 from public.automation_events e join before_rows b on b.id = e.id where b.who = 'target' and b.tied and e.status in ('received', 'processing'))
     or exists (select 1 from public.meta_events e join before_rows b on b.id = e.id where b.who = 'target' and e.status = 'pending') then
    raise exception 'TEST_FAIL: a pending alert or event about the erased customer would still be sent or processed';
  end if;
  -- a worker that still held a rejected event reports a passing failure after the erasure: the event stays rejected and
  -- is never put back for another claim (zella_complete_event acts only on an event still processing; CodeAnt on #696)
  if exists (select 1 from public.automation_events e join before_rows b on b.id = e.id
              where b.who = 'target' and b.tied and e.status = 'rejected'
                and public.zella_complete_event(e.id, false, 'rate_limited', 'try again') is distinct from 'ignored')
     or exists (select 1 from public.automation_events e join before_rows b on b.id = e.id
                 where b.who = 'target' and b.tied and e.status in ('received', 'processing'))
     or not exists (select 1 from public.automation_events e join before_rows b on b.id = e.id where b.who = 'target' and e.status = 'rejected') then
    raise exception 'TEST_FAIL: a late completion put a rejected event about the erased customer back for another claim';
  end if;
  if not exists (select 1 from public.automation_events e join before_rows b on b.id = e.id where b.who = 'target' and b.tied
                   and e.payload ->> 'customer_id' = target::text and e.payload ->> 'status' = '[removed]' and e.payload ->> 'text' = '[removed]') then
    raise exception 'TEST_FAIL: the event lost its ids or kept its words';
  end if;
  if exists (select 1 from public.audit_logs l join before_rows b on b.id = l.id where b.who = 'target' and b.tbl = 'audit_logs'
               and (l.ip_address is not null or l.user_agent is not null or l.new_data::text like '%true%')) then
    raise exception 'TEST_FAIL: an audit record kept an address, a browser or a true/false answer';
  end if;
  -- a workflow run: the step it stopped at is cleared; the provider references keep their shape and keys (which
  -- provider was called stays known, and the run still counts as one a provider received), never their values
  if not exists (select 1 from public.workflow_executions w join before_rows b on b.id = w.id where b.who = 'target'
                   and w.current_step is null and w.provider_refs = '{"sms": "[removed]", "telnyx": {"to": "[removed]", "message_id": "[removed]"}}'::jsonb) then
    raise exception 'TEST_FAIL: the workflow run kept its step or a provider reference''s value, or lost the references'' keys: %',
      (select jsonb_build_object('current_step', w.current_step, 'provider_refs', w.provider_refs) from public.workflow_executions w join before_rows b on b.id = w.id where b.who = 'target');
  end if;
  if exists (select 1 from public.sms_messages m join before_rows b on b.id = m.id where b.who = 'target' and m.status = 'queued') then
    raise exception 'TEST_FAIL: a staff text about the erased customer is still queued';
  end if;
end $$;
rollback;
