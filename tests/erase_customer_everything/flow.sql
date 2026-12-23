-- Zella Voice: erasing a customer erases everything about them (owner decision D-139, PRV-5), on the isolated build of
-- production's schema (QA-1; fake values, SEC-4). Rolled back at the end.
-- Three customers get the same full set of rows in every table the erasure covers: the target and a neighbour in one
-- business, and a customer of another business. Every free text, name, number and address of a customer carries a
-- marker word (TARGETSECRET, NEIGHBOURSECRET, OTHERSECRET) or the customer's own number or email.
-- After the target's erasure request is fulfilled:
--   1. no row about the target holds its marker, number or email anywhere, except the opt-out record (NN-8);
--   2. keys, links, statuses kept as listed, amounts kept, the secret field rows deleted, files marked removed;
--   3. every row of the neighbour and of the other business is exactly as before (TEN-7);
--   4. staff, a manager and another business's owner were refused first.
begin;

create temporary table fx (tbl text not null, keycol text not null, key text not null, who text not null) on commit drop;

create function pg_temp.reg(p_tbl text, p_keycol text, p_key text, p_who text) returns void language sql as
$$ insert into fx values (p_tbl, p_keycol, p_key, p_who) $$;

-- one customer's full set of rows (triggers and foreign key triggers are off while it is built: replica mode)
create function pg_temp.make(biz uuid, cust uuid, other_cust uuid, auto uuid, who text, m text, phone text, mail text) returns void
language plpgsql as $$
declare call_id uuid; conv uuid; appt uuid; rec uuid; cb uuid; chg uuid; spam uuid; em uuid; plan uuid; x uuid; ext text := 'ext-' || who;
begin
  insert into public.calls (business_id, customer_id, direction, status, from_number, to_number, transcript, summary, recording_url,
                            external_call_id, escalation_reason, outcome_note, failure_context, failure_reason)
    values (biz, cust, 'inbound', 'completed', phone, '+15555550199', m || ' transcript', m || ' summary', 'https://example.com/' || m,
            ext, m || ' escalation', m || ' outcome note', jsonb_build_object('said', m), m || ' failure') returning id into call_id;
  perform pg_temp.reg('calls', 'id', call_id::text, who);
  insert into public.conversations (business_id, customer_id, channel, subject) values (biz, cust, 'sms', m || ' subject') returning id into conv;
  perform pg_temp.reg('conversations', 'id', conv::text, who);
  insert into public.appointments (business_id, customer_id, title, description, start_time, end_time, location, meeting_url, internal_notes,
                                   cancel_reason, conflict_note, attendance_note, metadata)
    values (biz, cust, m || ' haircut', m || ' description', now() - interval '3 days', now() - interval '3 days' + interval '1 hour',
            m || ' street', 'https://example.com/meet/' || m, m || ' internal', m || ' cancel', m || ' conflict', m || ' attendance',
            jsonb_build_object('note', m)) returning id into appt;
  perform pg_temp.reg('appointments', 'id', appt::text, who);
  insert into public.crm_records (business_id, customer_id, type_key, title, status, data, unique_key)
    values (biz, cust, 'vehicle', m || ' car', 'open', jsonb_build_object('plate', m), m || '-plate') returning id into rec;
  perform pg_temp.reg('crm_records', 'id', rec::text, who);
  insert into public.callbacks (business_id, customer_id, call_id, reason, contact_number, summary, note)
    values (biz, cust, call_id, 'requested', phone, m || ' callback', m || ' note') returning id into cb;
  perform pg_temp.reg('callbacks', 'id', cb::text, who);
  -- a finished callback with a free text outcome (zella_stop_callbacks_for stores its p_reason there)
  insert into public.callbacks (business_id, customer_id, call_id, reason, status, outcome)
    values (biz, cust, call_id, 'requested', 'completed', m || ' said stop') returning id into x;
  perform pg_temp.reg('callbacks', 'id', x::text, who);
  -- a finished callback whose free text outcome looks like a code (lower case words joined by underscores)
  insert into public.callbacks (business_id, customer_id, call_id, reason, status, outcome)
    values (biz, cust, call_id, 'requested', 'completed', lower(m) || '_moved_to_maple_street') returning id into x;
  perform pg_temp.reg('callbacks', 'id', x::text, who);
  -- a second callback whose outcome is a code: kept (statuses and codes stay, D-139)
  insert into public.callbacks (business_id, customer_id, call_id, reason, status, outcome)
    values (biz, cust, call_id, 'requested', 'cancelled', 'do_not_contact') returning id into x;
  perform pg_temp.reg('callbacks', 'id', x::text, who);
  insert into public.customer_charges (business_id, customer_id, kind, number, description, amount_minor, currency, status, record_id)
    values (biz, cust, 'invoice', 'INV-' || who, m || ' invoice', 12345, 'USD', 'paid', rec) returning id into chg;
  perform pg_temp.reg('customer_charges', 'id', chg::text, who);
  insert into public.spam_incidents (business_id, customer_id, channel, sender, sender_display, risk_score, risk_level, action, dedupe_key, workflow_result)
    values (biz, cust, 'sms', phone, m || ' display', 10, 'low', 'flagged', 'sms:' || phone, jsonb_build_object('who', m)) returning id into spam;
  perform pg_temp.reg('spam_incidents', 'id', spam::text, who);
  insert into public.email_messages (business_id, customer_id, conversation_id, direction, status, from_email, to_email, cc, bcc, subject, body_text, body_html, metadata)
    values (biz, cust, conv, 'outbound', 'sent', 'shop@example.com', mail, mail, mail, m || ' subject', m || ' body', '<p>' || m || '</p>', jsonb_build_object('to', mail))
    returning id into em;
  perform pg_temp.reg('email_messages', 'id', em::text, who);
  insert into public.recurring_plans (business_id, customer_id, title, frequency, weekday, start_at, starts_on, notes)
    values (biz, cust, m || ' weekly', 'weekly', 1, '09:00', current_date, m || ' notes') returning id into plan;
  perform pg_temp.reg('recurring_plans', 'id', plan::text, who);

  insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, channel, due_at, reason, error, status)
    values (biz, appt, cust, 'reminder', 'sms', now(), m || ' reason', m || ' error', 'sent') returning id into x;
  perform pg_temp.reg('appointment_reminders', 'id', x::text, who);
  insert into public.automation_runs (automation_id, business_id, customer_id, status, trigger_data, execution_log, error_message)
    values (auto, biz, cust, 'completed', jsonb_build_object('phone', phone), jsonb_build_array(m), m || ' error') returning id into x;
  perform pg_temp.reg('automation_runs', 'id', x::text, who);
  insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message)
    values (biz, call_id, cust, 'message', m || ' name', phone, m || ' message') returning id into x;
  perform pg_temp.reg('call_messages', 'id', x::text, who);
  insert into public.customer_consents (business_id, customer_id, kind, scope, status, given_by_customer_id, given_at, evidence, revoke_reason)
    values (biz, cust, 'photo_media', m || ' scope', 'granted', cust, now(), m || ' evidence', m || ' revoke') returning id into x;
  perform pg_temp.reg('customer_consents', 'id', x::text, who);
  insert into public.customer_pending_changes (business_id, customer_id, field, new_value, source, status)
    values (biz, cust, 'email', mail, 'call', 'pending') returning id into x;
  perform pg_temp.reg('customer_pending_changes', 'id', x::text, who);
  insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind, permissions, note, revoke_reason)
    values (biz, cust, other_cust, 'household', '{pickup}', m || ' note', m || ' revoke') returning id into x;
  perform pg_temp.reg('customer_relationships', 'id', x::text, who);
  insert into public.customer_requests (business_id, customer_id, kind, summary, source, due_at, resolution_note)
    values (biz, cust, 'complaint', m || ' complaint', 'phone', now(), m || ' resolution') returning id into x;
  perform pg_temp.reg('customer_requests', 'id', x::text, who);
  insert into public.duplicate_reviews (business_id, customer_id, incoming) values (biz, cust, jsonb_build_object('phone', phone)) returning id into x;
  perform pg_temp.reg('duplicate_reviews', 'id', x::text, who);
  insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, status, outcome_notes, vars)
    values (biz, cust, 'check_in', 'sms', now(), 'done', m || ' outcome', jsonb_build_object('name', m)) returning id into x;
  perform pg_temp.reg('followup_tasks', 'id', x::text, who);
  insert into public.knowledge_gaps (business_id, call_id, customer_id, question, question_key, suggested_title, suggested_answer)
    values (biz, call_id, cust, m || ' question', m || '-key', m || ' title', m || ' answer') returning id into x;
  perform pg_temp.reg('knowledge_gaps', 'id', x::text, who);
  insert into public.lead_submissions (business_id, kind, channel, status, customer_id, source, summary)
    values (biz, 'form', 'web', 'accepted', cust, jsonb_build_object('email', mail), m || ' summary') returning id into x;
  perform pg_temp.reg('lead_submissions', 'id', x::text, who);
  insert into public.message_drafts (business_id, customer_id, body, reason, status) values (biz, cust, m || ' draft', m || ' reason', 'pending') returning id into x;
  perform pg_temp.reg('message_drafts', 'id', x::text, who);
  insert into public.meta_contacts (business_id, channel, external_id, display_name, customer_id, conversation_id)
    values (biz, 'messenger', m || '-psid', m || ' display', cust, conv) returning id into x;
  perform pg_temp.reg('meta_contacts', 'id', x::text, who);
  insert into public.quotes (business_id, customer_id, title, status) values (biz, cust, m || ' quote', 'issued') returning id into x;
  perform pg_temp.reg('quotes', 'id', x::text, who);
  insert into public.sms_messages (business_id, customer_id, conversation_id, direction, status, from_number, to_number, message_body, metadata)
    values (biz, cust, conv, 'inbound', 'received', phone, '+15555550199', m || ' text', jsonb_build_object('from', phone)) returning id into x;
  perform pg_temp.reg('sms_messages', 'id', x::text, who);
  insert into public.waitlist_entries (business_id, customer_id, title, notes, preferences) values (biz, cust, m || ' wait', m || ' notes', m || ' prefs') returning id into x;
  perform pg_temp.reg('waitlist_entries', 'id', x::text, who);
  insert into public.crm_tasks (business_id, customer_id, kind, title, body) values (biz, cust, 'follow_up', m || ' task', m || ' body') returning id into x;
  perform pg_temp.reg('crm_tasks', 'id', x::text, who);
  insert into public.data_rights_requests (business_id, customer_id, kind, requester_name, requester_contact, note)
    values (biz, cust, 'export', m || ' requester', mail, m || ' note') returning id into x;
  perform pg_temp.reg('data_rights_requests', 'id', x::text, who);
  -- kept on purpose: the opt-out record (NN-8)
  insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source)
    values (biz, cust, right(phone, 10), 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword') returning id into x;
  perform pg_temp.reg('contact_consents', 'id', x::text, who);

  -- child rows
  insert into public.conversation_messages (conversation_id, business_id, sender_type, content, metadata)
    values (conv, biz, 'customer', m || ' hello', jsonb_build_object('from', phone)) returning id into x;
  perform pg_temp.reg('conversation_messages', 'id', x::text, who);
  insert into public.conversation_notes (business_id, conversation_id, body) values (biz, conv, m || ' staff note') returning id into x;
  perform pg_temp.reg('conversation_notes', 'id', x::text, who);
  insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, conversation_id, status, last_error)
    values (biz, 'page-1', 'messenger', 'message', m || '-psid', m || ' reply', conv, 'queued', m || ' could not be reached') returning id into x;
  perform pg_temp.reg('meta_outbox', 'id', x::text, who);
  insert into public.social_flows (conversation_id, business_id, step, answers, offered)
    values (conv, biz, 'done', jsonb_build_object('need', m), jsonb_build_array(m));
  perform pg_temp.reg('social_flows', 'conversation_id', conv::text, who);
  insert into public.call_insights (business_id, call_id, status, intent, summary, details, unresolved)
    values (biz, call_id, 'done', m || ' intent', m || ' insight', jsonb_build_object('said', m), jsonb_build_array(m)) returning id into x;
  perform pg_temp.reg('call_insights', 'id', x::text, who);
  insert into public.ai_answer_reports (business_id, call_id, what_was_wrong, correct_answer) values (biz, call_id, m || ' wrong', m || ' right') returning id into x;
  perform pg_temp.reg('ai_answer_reports', 'id', x::text, who);
  insert into public.ai_response_samples (business_id, call_id, note) values (biz, call_id, m || ' sample') returning id into x;
  perform pg_temp.reg('ai_response_samples', 'id', x::text, who);
  insert into public.store_lookup_guards (business_id, provider_call_id, caller_number) values (biz, ext, phone);
  perform pg_temp.reg('store_lookup_guards', 'provider_call_id', ext, who);
  insert into public.callback_attempts (callback_id, business_id, attempt_no, outcome, notes, error, initiated_by)
    values (cb, biz, 1, 'no_answer', m || ' attempt', m || ' provider error', 'staff') returning id into x;
  perform pg_temp.reg('callback_attempts', 'id', x::text, who);
  insert into public.crm_record_events (business_id, record_id, kind, detail) values (biz, rec, 'note', m || ' event') returning id into x;
  perform pg_temp.reg('crm_record_events', 'id', x::text, who);
  insert into public.crm_record_secrets (record_id, business_id, field_key, value) values (rec, biz, 'gate_code', m || ' 1234');
  perform pg_temp.reg('crm_record_secrets', 'record_id', rec::text, who);
  insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, caption, status)
    values (biz, rec, biz || '/' || rec || '/' || who || '.jpg', m || ' photo.jpg', 'image/jpeg', 100, 'photo', m || ' caption', 'ready') returning id into x;
  perform pg_temp.reg('crm_record_files', 'id', x::text, who);
  insert into public.record_approvals (business_id, record_id, charge_id, kind, title, amount_minor, currency, note)
    values (biz, rec, chg, 'estimate', m || ' approval', 5000, 'USD', m || ' note') returning id into x;
  perform pg_temp.reg('record_approvals', 'id', x::text, who);
  insert into public.record_milestones (business_id, record_id, kind, title, due_on, note) values (biz, rec, 'milestone', m || ' milestone', current_date, m || ' note') returning id into x;
  perform pg_temp.reg('record_milestones', 'id', x::text, who);
  insert into public.record_inspections (business_id, record_id, appointment_id, title, items)
    values (biz, rec, appt, m || ' inspection', jsonb_build_array(jsonb_build_object('label', 'Brakes', 'result', 'pass', 'note', m || ' brakes'),
                                                                     jsonb_build_object('label', 'Lights', 'result', 'fail', 'note', m || ' lights'))) returning id into x;
  perform pg_temp.reg('record_inspections', 'id', x::text, who);
  insert into public.record_exceptions (business_id, record_id, kind, detail) values (biz, rec, 'delayed', m || ' detail') returning id into x;
  perform pg_temp.reg('record_exceptions', 'id', x::text, who);
  insert into public.record_credits (business_id, record_id, kind, units, note) values (biz, rec, 'grant', 1, m || ' credit') returning id into x;
  perform pg_temp.reg('record_credits', 'id', x::text, who);
  insert into public.job_dispatch (appointment_id, business_id, status, note) values (appt, biz, 'completed', m || ' dispatch');
  perform pg_temp.reg('job_dispatch', 'appointment_id', appt::text, who);
  insert into public.recurring_visits (plan_id, business_id, occurs_on, outcome, reason) values (plan, biz, current_date, 'skipped', m || ' skipped') returning id into x;
  perform pg_temp.reg('recurring_visits', 'id', x::text, who);
  insert into public.customer_charge_payments (charge_id, business_id, kind, amount_minor, method, source, note)
    values (chg, biz, 'payment', 12345, 'cash', 'manual', m || ' paid') returning id into x;
  perform pg_temp.reg('customer_charge_payments', 'id', x::text, who);
  insert into public.spam_incident_events (incident_id, business_id, kind, note, detail) values (spam, biz, 'note', m || ' spam note', jsonb_build_object('from', phone)) returning id into x;
  perform pg_temp.reg('spam_incident_events', 'id', x::text, who);
  insert into public.email_events (provider_event_id, type, email_message_id, business_id, to_email, detail)
    values ('evt-' || who, 'delivered', em, biz, mail, jsonb_build_object('to', mail)) returning id into x;
  perform pg_temp.reg('email_events', 'id', x::text, who);
end $$;

do $$
declare
  owner_id constant uuid := gen_random_uuid(); manager_id constant uuid := gen_random_uuid(); staff_id constant uuid := gen_random_uuid();
  other_owner_id constant uuid := gen_random_uuid();
  biz uuid; other_biz uuid; target uuid; neighbour uuid; neighbour2 uuid; elsewhere uuid; elsewhere2 uuid; auto_a uuid; auto_b uuid; erasure uuid;
begin
  set local session_replication_role = replica;
  insert into public.businesses (name, industry_id, is_active) select 'Erase everything test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active) select 'Erase everything other business', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into other_biz;
  insert into auth.users (id, email, email_confirmed_at) values
    (owner_id, 'owner@example.com', now()), (manager_id, 'manager@example.com', now()), (staff_id, 'staff@example.com', now()),
    (other_owner_id, 'other-owner@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values
    (biz, owner_id, 'owner', 'active'), (biz, manager_id, 'manager', 'active'), (biz, staff_id, 'staff', 'active'), (other_biz, other_owner_id, 'owner', 'active');
  insert into public.crm_record_types (business_id, key, singular, plural, statuses)
    select b, 'vehicle', 'Vehicle', 'Vehicles', '["open", "closed"]'::jsonb from unnest(array[biz, other_biz]) b;
  insert into public.automations (business_id, name, trigger_type) values (biz, 'Test automation', 'manual') returning id into auto_a;
  insert into public.automations (business_id, name, trigger_type) values (other_biz, 'Test automation', 'manual') returning id into auto_b;
  insert into public.customers (business_id, first_name, last_name, phone, email, address, notes, lost_reason, qualification)
    values (biz, 'TARGETSECRET', 'TARGETSECRET', '+15555550100', 'target@example.com', 'TARGETSECRET street', 'TARGETSECRET notes',
            'TARGETSECRET lost', '{"need": "TARGETSECRET"}') returning id into target;
  insert into public.customers (business_id, first_name, phone, email, notes) values (biz, 'NEIGHBOURSECRET', '+15555550101', 'neighbour@example.com', 'NEIGHBOURSECRET notes') returning id into neighbour;
  insert into public.customers (business_id, first_name, phone, email, notes) values (other_biz, 'OTHERSECRET', '+15555550102', 'other@example.com', 'OTHERSECRET notes') returning id into elsewhere;
  insert into public.customers (business_id, first_name) values (other_biz, 'OTHERSECRET relative') returning id into elsewhere2;
  -- the neighbour's relationship names another customer: links that point to the target are covered by
  -- tests/erase_customer_other_refs (D-139 follow up 4)
  insert into public.customers (business_id, first_name) values (biz, 'NEIGHBOURSECRET relative') returning id into neighbour2;
  perform pg_temp.reg('customers', 'id', target::text, 'target');
  perform pg_temp.reg('customers', 'id', neighbour::text, 'neighbour');
  perform pg_temp.reg('customers', 'id', elsewhere::text, 'other');
  perform pg_temp.make(biz, target, neighbour, auto_a, 'target', 'TARGETSECRET', '+15555550100', 'target@example.com');
  perform pg_temp.make(biz, neighbour, neighbour2, auto_a, 'neighbour', 'NEIGHBOURSECRET', '+15555550101', 'neighbour@example.com');
  perform pg_temp.make(other_biz, elsewhere, elsewhere2, auto_b, 'other', 'OTHERSECRET', '+15555550102', 'other@example.com');
  insert into public.data_rights_requests (business_id, customer_id, kind, requester_name, requester_contact, note)
    values (biz, target, 'erase', 'TARGETSECRET requester', 'target@example.com', 'TARGETSECRET asked') returning id into erasure;
  perform pg_temp.reg('data_rights_requests', 'id', erasure::text, 'target');
  set local session_replication_role = origin;

  perform set_config('zer.biz', biz::text, true); perform set_config('zer.other_biz', other_biz::text, true);
  perform set_config('zer.target', target::text, true); perform set_config('zer.elsewhere', elsewhere::text, true);
  perform set_config('zer.erasure', erasure::text, true);
  perform set_config('zer.owner', owner_id::text, true); perform set_config('zer.manager', manager_id::text, true); perform set_config('zer.staff', staff_id::text, true);
end $$;

-- every fixture row as it is now
create temporary table before_rows on commit drop as
  select fx.*, null::jsonb as row_json from fx;
do $$
declare f record; r jsonb;
begin
  for f in select * from fx loop
    execute format('select to_jsonb(t) from public.%I t where %I::text = $1', f.tbl, f.keycol) into r using f.key;
    if r is null then raise exception 'setup: % row % missing', f.tbl, f.key; end if;
    update before_rows set row_json = r where tbl = f.tbl and keycol = f.keycol and key = f.key;
  end loop;
end $$;

do $$
declare
  biz uuid := current_setting('zer.biz')::uuid; other_biz uuid := current_setting('zer.other_biz')::uuid;
  target uuid := current_setting('zer.target')::uuid; elsewhere uuid := current_setting('zer.elsewhere')::uuid;
  u text;
begin
  -- wrong roles and another business are refused (TEN-3, TEN-7)
  foreach u in array array[current_setting('zer.staff'), current_setting('zer.manager')] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    begin
      perform public.zella_erase_customer(biz, target);
      raise exception 'TEST_FAIL: a staff member or manager erased a customer';
    exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
    end;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', current_setting('zer.owner'), 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(other_biz, elsewhere);
    raise exception 'TEST_FAIL: an owner erased another business''s customer';
  exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  begin
    perform public.zella_erase_customer(biz, elsewhere);
    raise exception 'TEST_FAIL: an owner erased another business''s customer through their own business';
  exception when others then if sqlerrm <> 'NOT_FOUND' then raise; end if;
  end;
  -- the request is fulfilled as the owner, through the API role
  execute 'set local role authenticated';
  -- with a note: the done erasure record keeps no free text (D-139)
  perform public.zella_fulfil_data_rights_request(current_setting('zer.erasure')::uuid, 'TARGETSECRET verified by phone');
  execute 'reset role';
end $$;

do $$
declare f record; r jsonb; leaks text := ''; n integer;
begin
  for f in select * from before_rows loop
    execute format('select to_jsonb(t) from public.%I t where %I::text = $1', f.tbl, f.keycol) into r using f.key;
    if f.who <> 'target' then
      -- 3. the neighbour's and the other business's rows are exactly as before
      if r is distinct from f.row_json then raise exception 'TEST_FAIL: % row of the % changed: % -> %', f.tbl, f.who, f.row_json, r; end if;
    elsif f.tbl = 'crm_record_secrets' then
      if r is not null then raise exception 'TEST_FAIL: the record''s secret fields were not deleted'; end if;
    elsif f.tbl = 'contact_consents' then
      if r is distinct from f.row_json then raise exception 'TEST_FAIL: the opt-out record changed (NN-8)'; end if;
    else
      if r is null then raise exception 'TEST_FAIL: % row of the target was deleted', f.tbl; end if;
      -- 1. nothing personal left
      if r::text ~ '(TARGETSECRET|5555550100|target@example\.com)' then leaks := leaks || f.tbl || ': ' || r::text || E'\n'; end if;
    end if;
  end loop;
  if leaks <> '' then raise exception E'TEST_FAIL: personal data left after erasure:\n%', leaks; end if;
  select count(*) into n from before_rows where who = 'target';
  raise notice 'checked % target rows, % other rows', n, (select count(*) from before_rows where who <> 'target');
end $$;

-- 2. what is kept, and what is set
do $$
declare target uuid := current_setting('zer.target')::uuid; biz uuid := current_setting('zer.biz')::uuid;
begin
  if not exists (select 1 from public.data_rights_requests where id = current_setting('zer.erasure')::uuid and status = 'done'
                   and requester_name is null and requester_contact is null and note is null and kind = 'erase' and customer_id = target) then
    raise exception 'TEST_FAIL: the erasure request is not a minimal done record';
  end if;
  if not exists (select 1 from public.customer_charges where customer_id = target and amount_minor = 12345 and currency = 'USD' and number = 'INV-target' and status = 'paid' and description is null)
     or not exists (select 1 from public.customer_charge_payments p join public.customer_charges c on c.id = p.charge_id where c.customer_id = target and p.amount_minor = 12345 and p.note is null)
     or not exists (select 1 from public.record_approvals a join public.crm_records r on r.id = a.record_id where r.customer_id = target and a.amount_minor = 5000 and a.title = '[removed]') then
    raise exception 'TEST_FAIL: money amounts were not kept, or their descriptions were not removed';
  end if;
  if not exists (select 1 from public.crm_record_files f join public.crm_records r on r.id = f.record_id where r.customer_id = target and f.status = 'removed'
                   and f.removed_at is not null and f.purged_at is null and f.path like '%/target.jpg') then
    raise exception 'TEST_FAIL: the record''s files were not handed to the file clean up';
  end if;
  if not exists (select 1 from public.calls where customer_id = target and external_call_id = 'ext-target' and status = 'completed')
     or not exists (select 1 from public.provider_deletions where external_id = 'ext-target' and reason = 'customer_erasure' and business_id = biz) then
    raise exception 'TEST_FAIL: the call''s provider reference or its Vapi deletion is missing';
  end if;
  if not exists (select 1 from public.message_drafts where customer_id = target and status = 'dismissed')
     or not exists (select 1 from public.customer_pending_changes where customer_id = target and status = 'rejected')
     or not exists (select 1 from public.meta_outbox o join public.conversations c on c.id = o.conversation_id where c.customer_id = target and o.status = 'cancelled') then
    raise exception 'TEST_FAIL: pending drafts, changes or outgoing messages were not stopped';
  end if;
  if not exists (select 1 from public.record_inspections i join public.crm_records r on r.id = i.record_id where r.customer_id = target
                   and i.items = '[{"label": "Brakes", "result": "pass"}, {"label": "Lights", "result": "fail"}]'::jsonb) then
    raise exception 'TEST_FAIL: inspection items lost their order or their results';
  end if;
  if not exists (select 1 from public.callbacks where customer_id = target and outcome = 'do_not_contact' and status = 'cancelled')
     or not exists (select 1 from public.callbacks where customer_id = target and outcome = '[removed]') then
    raise exception 'TEST_FAIL: a callback outcome code was not kept, or a free text outcome was not removed';
  end if;
  if exists (select 1 from public.callbacks where customer_id = target and lower(outcome) like '%targetsecret%') then
    raise exception 'TEST_FAIL: a free text callback outcome shaped like a code was kept';
  end if;
  if not exists (select 1 from public.calls where customer_id = target and failure_reason = '[removed]') then
    raise exception 'TEST_FAIL: the failed call lost its failure marker';
  end if;
  if not exists (select 1 from public.customers where id = target and first_name = 'Deleted' and status = 'archived' and do_not_contact) then
    raise exception 'TEST_FAIL: the customer was not erased';
  end if;
end $$;

rollback;
