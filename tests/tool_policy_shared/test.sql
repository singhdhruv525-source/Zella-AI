-- sql/zella_tool_policy_shared.sql: one tool policy for the Brain and the legacy voice actions; emergencies are never
-- turned off. Two businesses (TEN-7). Test rows only; everything is rolled back. Nothing is sent.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name) values ('f2000000-0000-0000-0000-00000000000a', 'Tools off A'), ('f2000000-0000-0000-0000-00000000000b', 'Tools on B');
insert into public.ai_agents (id, business_id, name, agent_type, is_default) values
  ('f3000000-0000-0000-0000-00000000000a', 'f2000000-0000-0000-0000-00000000000a', 'Receptionist', 'receptionist', true),
  ('f3000000-0000-0000-0000-00000000000b', 'f2000000-0000-0000-0000-00000000000b', 'Receptionist', 'receptionist', true);
-- A switched off messages, transfers and (not allowed) emergency reporting; B switched nothing off
-- A also switched emergency handling off (escalation_rules.emergency_enabled false): neither may stop emergencies
insert into public.ai_agent_configs (agent_id, business_id, business_context, escalation_rules) values
  ('f3000000-0000-0000-0000-00000000000a', 'f2000000-0000-0000-0000-00000000000a', '{"disabled_tools": ["take_message", "transfer_to_human", "report_emergency"]}', '{"emergency_enabled": false, "transfer_enabled": true, "transfer_number": "+15555550191", "transfer_open_hours_only": false}'),
  ('f3000000-0000-0000-0000-00000000000b', 'f2000000-0000-0000-0000-00000000000b', '{}', '{}');
insert into public.businesses (id, name) values
  ('f2000000-0000-0000-0000-00000000000c', 'Screened C'), ('f2000000-0000-0000-0000-00000000000d', 'Setup off D'),
  ('f2000000-0000-0000-0000-00000000000e', 'No scheduling E'), ('f2000000-0000-0000-0000-00000000000f', 'Control F');
insert into public.ai_agents (id, business_id, name, agent_type, is_default) values
  ('f3000000-0000-0000-0000-00000000000c', 'f2000000-0000-0000-0000-00000000000c', 'Receptionist', 'receptionist', true),
  ('f3000000-0000-0000-0000-00000000000d', 'f2000000-0000-0000-0000-00000000000d', 'Receptionist', 'receptionist', true),
  ('f3000000-0000-0000-0000-00000000000e', 'f2000000-0000-0000-0000-00000000000e', 'Receptionist', 'receptionist', true),
  ('f3000000-0000-0000-0000-00000000000f', 'f2000000-0000-0000-0000-00000000000f', 'Receptionist', 'receptionist', true);
insert into public.ai_agent_configs (agent_id, business_id, business_context, appointment_rules) values
  ('f3000000-0000-0000-0000-00000000000c', 'f2000000-0000-0000-0000-00000000000c', '{"disabled_tools": ["take_message", "transfer_to_human"]}', '{}'),
  ('f3000000-0000-0000-0000-00000000000d', 'f2000000-0000-0000-0000-00000000000d', '{}', '{"can_book": false}'),
  ('f3000000-0000-0000-0000-00000000000e', 'f2000000-0000-0000-0000-00000000000e', '{}', '{}'),
  ('f3000000-0000-0000-0000-00000000000f', 'f2000000-0000-0000-0000-00000000000f', '{}', '{}');
-- F passes calls to a person: an emergency there is transferred (the control for the case below)
update public.ai_agent_configs set escalation_rules = '{"transfer_enabled": true, "transfer_number": "+15555550192", "transfer_open_hours_only": false}'
 where agent_id = 'f3000000-0000-0000-0000-00000000000f';
insert into public.business_capabilities (business_id, capability, enabled) values ('f2000000-0000-0000-0000-00000000000e', 'scheduling', false);
insert into public.spam_list_entries (business_id, list, channel, value_type, value, reason) values
  ('f2000000-0000-0000-0000-00000000000c', 'block', 'call', 'phone', public.zella_digits('+15555550177'), 'Test block');

do $$
declare r jsonb; n integer;
begin
  -- the policy, one answer for both paths
  assert public.zella_tool_refusal('f2000000-0000-0000-0000-00000000000a', 'take_message') ->> 'status' = 'not_available', 'A take_message';
  assert public.zella_tool_refusal('f2000000-0000-0000-0000-00000000000a', 'report_emergency') is null, 'a business setting turned emergencies off';
  assert public.zella_tool_refusal('f2000000-0000-0000-0000-00000000000b', 'take_message') is null, 'B is affected by A''s settings';

  -- the Brain: A's switched off tool is refused with the policy's words; its emergency tool is never refused by it
  r := public.zella_ai_tool(null, 'f2000000-0000-0000-0000-00000000000a', 'take_message', '{}', null);
  assert r ->> 'status' = 'not_available' and r ->> 'say' = 'This business does not use that. Offer to take a message instead.', 'Brain A: ' || r::text;
  r := public.zella_ai_tool(null, 'f2000000-0000-0000-0000-00000000000a', 'report_emergency', '{"phone": "+15555550100", "summary": "Fire in the kitchen"}', null);
  assert coalesce(r ->> 'status', '') not in ('not_available', 'not_enabled'), 'Brain refused an emergency: ' || r::text;
  assert exists (select 1 from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000a' and kind = 'emergency' and message = 'Fire in the kitchen'), 'the Brain''s emergency was not recorded';

  -- the legacy actions: A's message and transfer are refused before anything is written, with the same words
  select count(*) into n from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000a';
  r := public.zella_ai_voice(null, 'f2000000-0000-0000-0000-00000000000a', 'message', '{"phone": "+15555550100", "message": "Call me"}');
  assert r ->> 'status' = 'not_available' and r ->> 'say' = 'This business does not use that. Offer to take a message instead.', 'legacy message A: ' || r::text;
  -- a transfer the business switched off goes the base way: the call is set up and marked for a person, and a high
  -- priority callback is queued for a caller with a number (never a dead end)
  r := public.zella_ai_voice('zt-call-a1', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"phone": "+15555550100", "caller_number": "+15555550100", "reason": "customer_requests_human"}');
  assert r ->> 'status' = 'no_one_available', 'legacy transfer A: ' || r::text;
  assert exists (select 1 from public.calls where external_call_id = 'zt-call-a1' and business_id = 'f2000000-0000-0000-0000-00000000000a'
                   and needs_human and transfer_status = 'no_one_available'), 'the call was not set up and marked for a person';
  -- with sql/zella_one_callback_per_transfer.sql applied (D-95) the call's one hand over callback may carry either
  -- reason, and there is exactly one; without it, main's check as it was
  assert case when not (md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure)) in ('b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705', '0c1142fb262d5883b2b7545d9766ec3f', '5f43e8e3122f1e88f58bd4f3d1d92bd4')) then
           exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-call-a1'
                   and b.reason = 'needs_human' and b.priority in ('high', 'urgent'))
         else (select count(*) = 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-call-a1'
                 and b.reason in ('needs_human', 'transfer_failed') and b.priority in ('high', 'urgent') and b.status not in ('completed', 'cancelled', 'needs_review')) end, 'no high priority callback for the transfer';
  assert (select count(*) from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000a') = n, 'a refused action wrote a message';

  -- the legacy emergency action is never refused: it records the emergency
  r := public.zella_ai_voice(null, 'f2000000-0000-0000-0000-00000000000a', 'emergency', '{"phone": "+15555550100", "summary": "Water everywhere"}');
  assert coalesce(r ->> 'status', '') not in ('not_available', 'not_enabled'), 'legacy emergency refused: ' || r::text;
  assert exists (select 1 from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000a' and kind = 'emergency' and message = 'Water everywhere'), 'the emergency was not recorded';

  -- an earlier transfer attempt on the call is kept: the fallback marks the call for a person and queues the callback
  -- without turning 'attempted' into 'no_one_available'
  insert into public.calls (business_id, direction, status, external_call_id, from_number, transfer_status)
  values ('f2000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-call-a2', '+15555550104', 'attempted');
  r := public.zella_ai_voice('zt-call-a2', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"phone": "+15555550104", "caller_number": "+15555550104", "reason": "customer_requests_human"}');
  assert r ->> 'status' = 'no_one_available', 'legacy transfer A again: ' || r::text;
  assert exists (select 1 from public.calls where external_call_id = 'zt-call-a2' and transfer_status = 'attempted' and needs_human), 'an attempted transfer was overwritten: '
    || (select transfer_status || '/' || needs_human from public.calls where external_call_id = 'zt-call-a2');
  -- with sql/zella_one_callback_per_transfer.sql applied (D-95) the call's one hand over callback may carry either
  -- reason, and there is exactly one; without it, main's check as it was
  assert case when not (md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure)) in ('b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705', '0c1142fb262d5883b2b7545d9766ec3f', '5f43e8e3122f1e88f58bd4f3d1d92bd4')) then
           exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-call-a2'
                   and b.reason = 'needs_human' and b.priority in ('high', 'urgent'))
         else (select count(*) = 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-call-a2'
                 and b.reason in ('needs_human', 'transfer_failed') and b.priority in ('high', 'urgent') and b.status not in ('completed', 'cancelled', 'needs_review')) end, 'no callback after an earlier attempt';

  -- the caller screening decision still wins over the business's policy (C switched messages and transfers off, and
  -- this caller is blocked): "end the call", never "offer a message"
  r := public.zella_ai_voice(null, 'f2000000-0000-0000-0000-00000000000c', 'message', '{"caller_number": "+15555550177", "phone": "+15555550177", "message": "Call me"}');
  assert r ->> 'status' = 'screened', 'screening lost to the policy (message): ' || r::text;
  r := public.zella_ai_voice(null, 'f2000000-0000-0000-0000-00000000000c', 'transfer', '{"caller_number": "+15555550177", "phone": "+15555550177"}');
  assert r ->> 'status' = 'screened', 'screening lost to the policy (transfer): ' || r::text;

  -- the parts of the Brain's check that #228 missed: setup turned bookings off (D) and no scheduling (E) are refused
  -- with nothing written; the same request for F, which has both, is not refused by the policy
  select count(*) into n from public.appointments where business_id in ('f2000000-0000-0000-0000-00000000000d', 'f2000000-0000-0000-0000-00000000000e');
  r := public.zella_ai_tool(null, 'f2000000-0000-0000-0000-00000000000d', 'book_appointment', '{"caller_number": "+15555550102", "start": "2027-01-04T10:00:00-05:00"}', 'zt-book-d');
  assert r ->> 'status' = 'not_available' and r ->> 'say' like 'The team handles bookings%', 'setup off D: ' || r::text;
  r := public.zella_ai_tool(null, 'f2000000-0000-0000-0000-00000000000e', 'book_appointment', '{"caller_number": "+15555550103", "start": "2027-01-04T10:00:00-05:00"}', 'zt-book-e');
  assert r ->> 'status' = 'not_available' and r ->> 'say' like 'This business does not take bookings by phone%', 'no scheduling E: ' || r::text;
  assert (select count(*) from public.appointments where business_id in ('f2000000-0000-0000-0000-00000000000d', 'f2000000-0000-0000-0000-00000000000e')) = n, 'a refused booking wrote something';
  assert public.zella_tool_refusal('f2000000-0000-0000-0000-00000000000f', 'book_appointment') is null, 'control F refused';
  assert public.zella_tool_refusal('f2000000-0000-0000-0000-00000000000f', 'check_availability') is null, 'control F refused availability';
  assert public.zella_tool_refusal('f2000000-0000-0000-0000-00000000000d', 'cancel_appointment') is null, 'D''s cancel was refused though only booking is off';

  -- the screens ask the server whether emergencies are always on
  assert public.zella_emergencies_always_on(), 'the server does not say emergencies are always on';

  -- owner decision (4 Dec 2026): an emergency never overrides a switched off "pass calls to a person". A has a transfer
  -- number but switched transfer_to_human off: the emergency is recorded and alerted, and nobody is connected
  r := public.zella_ai_voice('zt-call-a3', 'f2000000-0000-0000-0000-00000000000a', 'emergency', '{"phone": "+15555550105", "caller_number": "+15555550105", "summary": "Smoke in the hall"}');
  assert r ->> 'status' = 'alerted' and r ->> 'say' like '%call emergency services%' and not (r ? 'transfer_number'), 'an emergency overrode the switched off transfer: ' || r::text;
  assert exists (select 1 from public.calls where external_call_id = 'zt-call-a3' and escalation_reason = 'emergency' and needs_human
                   and transfer_status is distinct from 'attempted'), 'the emergency call was set up for a transfer';
  assert exists (select 1 from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000a' and message = 'Smoke in the hall'), 'the emergency was not recorded';
  r := public.zella_ai_tool('zt-call-a4', 'f2000000-0000-0000-0000-00000000000a', 'report_emergency', '{"phone": "+15555550106", "summary": "Gas smell"}', 'zt-em-a4');
  assert r::text not like '%transfer_number%', 'the Brain''s emergency overrode the switched off transfer: ' || r::text;
  -- F passes calls to a person: the emergency is transferred as before
  r := public.zella_ai_voice('zt-call-f1', 'f2000000-0000-0000-0000-00000000000f', 'emergency', '{"phone": "+15555550107", "caller_number": "+15555550107", "summary": "Flooding"}');
  assert r ->> 'status' = 'transfer' and r ->> 'transfer_number' = '+15555550192', 'F''s emergency was not transferred: ' || r::text;

  -- owner decision (#235 item 6): a switched off transfer still marks the call for a person and queues one callback on
  -- EVERY phone path, the Brain's too, and the Brain path stays idempotent (a repeat makes no second callback)
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f2000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-call-b1', '+15555550121');
  r := public.zella_ai_tool('zt-call-b1', 'f2000000-0000-0000-0000-00000000000a', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-b1-1');
  assert r ->> 'status' = 'no_one_available' and not (r ? 'transfer_number'), 'Brain: a switched off transfer was only refused: ' || r::text;
  assert exists (select 1 from public.calls where external_call_id = 'zt-call-b1' and needs_human and transfer_status = 'no_one_available'), 'Brain: the call was not marked for a person';
  r := public.zella_ai_tool('zt-call-b1', 'f2000000-0000-0000-0000-00000000000a', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-b1-1');
  r := public.zella_ai_tool('zt-call-b1', 'f2000000-0000-0000-0000-00000000000a', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-b1-2');
  -- with sql/zella_one_callback_per_transfer.sql applied (D-95): exactly one callback of either hand over reason in
  -- total; without it, main's check as it was
  assert case when not (md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure)) in ('b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705', '0c1142fb262d5883b2b7545d9766ec3f', '5f43e8e3122f1e88f58bd4f3d1d92bd4')) then
           (select count(*) from public.callbacks where business_id = 'f2000000-0000-0000-0000-00000000000a' and public.zella_digits(contact_number) = public.zella_digits('+15555550121')
            and reason = 'needs_human' and priority in ('high', 'urgent')) = 1
         else (select count(*) = 1 from public.callbacks where business_id = 'f2000000-0000-0000-0000-00000000000a' and public.zella_digits(contact_number) = public.zella_digits('+15555550121')
                 and reason in ('needs_human', 'transfer_failed') and priority in ('high', 'urgent')) end, 'Brain: not exactly one callback';
  -- the base path's own checks still come first: "use the emergency action" for a claimed emergency (no callback) ...
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f2000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-call-b2', '+15555550122');
  r := public.zella_ai_tool('zt-call-b2', 'f2000000-0000-0000-0000-00000000000a', 'transfer_to_human', '{"reason": "emergency"}', 'zt-b2-1');
  assert r ->> 'status' = 'use_emergency', 'Brain: a claimed emergency took the callback fallback: ' || r::text;
  r := public.zella_ai_voice('zt-call-b2', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"reason": "emergency", "phone": "+15555550122"}');
  assert r ->> 'status' = 'use_emergency', 'legacy: a claimed emergency took the callback fallback: ' || r::text;
  assert not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550122')), 'a claimed emergency queued a callback';
  -- ... and a reason the business didn't tick is declined, with no staff work
  update public.ai_agent_configs set escalation_rules = escalation_rules || '{"triggers": ["upset_customer"]}' where agent_id = 'f3000000-0000-0000-0000-00000000000a';
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f2000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-call-b3', '+15555550123');
  r := public.zella_ai_voice('zt-call-b3', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"reason": "customer_requests_human", "phone": "+15555550123"}');
  assert r ->> 'status' = 'not_for_this', 'legacy: an unticked reason took the callback fallback: ' || r::text;
  r := public.zella_ai_tool('zt-call-b3', 'f2000000-0000-0000-0000-00000000000a', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-b3-1');
  assert r ->> 'status' = 'not_for_this', 'Brain: an unticked reason took the callback fallback: ' || r::text;
  assert not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550123')), 'an unticked reason queued a callback';
  assert not exists (select 1 from public.calls where external_call_id = 'zt-call-b3' and needs_human), 'an unticked reason marked the call';
  update public.ai_agent_configs set escalation_rules = escalation_rules - 'triggers' where agent_id = 'f3000000-0000-0000-0000-00000000000a';

  -- review 6195918628 (Major): a stored transfer is never handed back once transfers are switched off. F transfers a
  -- caller; then F switches transfer_to_human off; the Brain's retry with the same key gets the refusal path (call
  -- marked, one callback), never the stored number, and no destination is given any more
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f2000000-0000-0000-0000-00000000000f', 'inbound', 'answered', 'zt-call-r1', '+15555550131');
  r := public.zella_ai_tool('zt-call-r1', 'f2000000-0000-0000-0000-00000000000f', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-r1');
  assert r ->> 'status' = 'transfer', 'F''s first transfer: ' || r::text;
  update public.ai_agent_configs set business_context = '{"disabled_tools": ["transfer_to_human"]}' where agent_id = 'f3000000-0000-0000-0000-00000000000f';
  r := public.zella_ai_tool('zt-call-r1', 'f2000000-0000-0000-0000-00000000000f', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-r1');
  assert r ->> 'status' = 'no_one_available' and not (r ? 'transfer_number'), 'a stored transfer was replayed after transfers were switched off: ' || r::text;
  assert exists (select 1 from public.calls where external_call_id = 'zt-call-r1' and needs_human), 'replay refused: the call was not marked';
  r := public.zella_ai_tool('zt-call-r1', 'f2000000-0000-0000-0000-00000000000f', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-r1');
  assert (select count(*) from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550131') and reason = 'needs_human') = 1,
    'replay refused: not exactly one callback';
  r := public.zella_transfer_destination('zt-call-r1', null, null, null);
  assert r ->> 'ok' = 'false', 'a destination was given while transfers are switched off: ' || r::text;
  update public.ai_agent_configs set business_context = '{}' where agent_id = 'f3000000-0000-0000-0000-00000000000f';
  -- still allowed: the replay and the destination work as before
  r := public.zella_ai_tool('zt-call-r1', 'f2000000-0000-0000-0000-00000000000f', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-r1');
  assert r ->> 'status' = 'transfer' and r ->> 'repeated' = 'true', 'an allowed replay changed: ' || r::text;
  assert public.zella_transfer_destination('zt-call-r1', null, null, null) ->> 'ok' = 'true', 'an allowed destination was refused';

  -- owner decision D-81: an emergency never overrides a switched off transfer, also at the destination check (A's
  -- emergency call zt-call-a3 carries the emergency marker; A has a transfer number but switched transfers off)
  r := public.zella_transfer_destination('zt-call-a3', null, null, null);
  assert r ->> 'ok' = 'false', 'the emergency marker bought a destination while transfers are off: ' || r::text;
  -- control: F passes calls to a person, and its emergency still gets the destination
  assert public.zella_transfer_destination('zt-call-f1', null, null, null) ->> 'ok' = 'true', 'F''s emergency lost its destination';

  -- owner decision D-83: with transfers ON and the business closed, an emergency still tries the on call person. G is
  -- closed today, passes calls to a person (open hours only) and has someone on call now
  insert into public.businesses (id, name, timezone) values ('f2000000-0000-0000-0000-000000000010', 'Closed G', 'America/Chicago');
  insert into public.ai_agents (id, business_id, name, agent_type, is_default) values
    ('f3000000-0000-0000-0000-000000000010', 'f2000000-0000-0000-0000-000000000010', 'Receptionist', 'receptionist', true);
  insert into public.ai_agent_configs (agent_id, business_id, business_context, escalation_rules) values
    ('f3000000-0000-0000-0000-000000000010', 'f2000000-0000-0000-0000-000000000010', '{}',
     '{"transfer_enabled": true, "transfer_number": "+15555550194", "transfer_open_hours_only": true}');
  insert into public.business_closures (business_id, starts_on, ends_on, label)
  values ('f2000000-0000-0000-0000-000000000010', (now() at time zone 'America/Chicago')::date, (now() at time zone 'America/Chicago')::date, 'Test closure');
  insert into public.staff_members (id, business_id, name, phone) values ('f4000000-0000-0000-0000-000000000010', 'f2000000-0000-0000-0000-000000000010', 'On call', '+15555550193');
  insert into public.on_call_settings (business_id, enabled, scope) values ('f2000000-0000-0000-0000-000000000010', true, 'after_hours');
  insert into public.on_call_shifts (business_id, staff_id, kind, starts_at, ends_at)
  values ('f2000000-0000-0000-0000-000000000010', 'f4000000-0000-0000-0000-000000000010', 'cover', now() - interval '1 hour', now() + interval '1 hour');
  assert (public.zella_business_open('f2000000-0000-0000-0000-000000000010') ->> 'open') = 'false', 'G is not closed for the test';
  r := public.zella_ai_voice('zt-call-g1', 'f2000000-0000-0000-0000-000000000010', 'emergency', '{"phone": "+15555550134", "caller_number": "+15555550134", "summary": "Burst pipe"}');
  r := public.zella_transfer_destination('zt-call-g1', null, null, null);
  assert r ->> 'ok' = 'true' and r ->> 'number' = '+15555550193' and r ->> 'on_call' = 'true', 'D-83: a closed business''s emergency did not try the on call person: ' || r::text;
  -- ... and with transfers OFF, never (D-81): the same closed business, the same on call person
  update public.ai_agent_configs set business_context = '{"disabled_tools": ["transfer_to_human"]}' where agent_id = 'f3000000-0000-0000-0000-000000000010';
  r := public.zella_ai_voice('zt-call-g2', 'f2000000-0000-0000-0000-000000000010', 'emergency', '{"phone": "+15555550135", "caller_number": "+15555550135", "summary": "Burst pipe"}');
  assert r ->> 'status' = 'alerted', 'D-81: the emergency was set up for a transfer: ' || r::text;
  r := public.zella_transfer_destination('zt-call-g2', null, null, null);
  assert r ->> 'ok' = 'false', 'D-81: a closed business''s emergency reached the on call person with transfers off: ' || r::text;
  -- a call that isn't an emergency, while closed with transfers on, keeps today's answer (the on call scope decides)
  update public.ai_agent_configs set business_context = '{}' where agent_id = 'f3000000-0000-0000-0000-000000000010';

  -- review 6195918628: a refusal processed after the provider reported the transfer's outcome keeps that outcome,
  -- and still marks the call and queues the callback
  insert into public.calls (business_id, direction, status, external_call_id, from_number, transfer_status) values
    ('f2000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-call-o1', '+15555550132', 'connected'),
    ('f2000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-call-o2', '+15555550133', 'failed');
  r := public.zella_ai_voice('zt-call-o1', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"reason": "customer_requests_human", "phone": "+15555550132"}');
  r := public.zella_ai_voice('zt-call-o2', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"reason": "customer_requests_human", "phone": "+15555550133"}');
  assert (select string_agg(external_call_id || '=' || transfer_status || ':' || needs_human, ',' order by external_call_id) from public.calls where external_call_id in ('zt-call-o1', 'zt-call-o2'))
         = 'zt-call-o1=connected:true,zt-call-o2=failed:true', 'a reported outcome was erased: '
         || (select string_agg(external_call_id || '=' || coalesce(transfer_status, 'null'), ',') from public.calls where external_call_id in ('zt-call-o1', 'zt-call-o2'));
  -- with sql/zella_one_callback_per_transfer.sql applied (D-95): each call has exactly one open hand over callback (the
  -- call the provider reported failed may carry transfer_failed), on its own number; without it, main's check as it was
  assert case when not (md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure)) in ('b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705', '0c1142fb262d5883b2b7545d9766ec3f', '5f43e8e3122f1e88f58bd4f3d1d92bd4')) then
           (select count(*) from public.callbacks where public.zella_digits(contact_number) in (public.zella_digits('+15555550132'), public.zella_digits('+15555550133')) and reason = 'needs_human') = 2
         else (select count(*) = 2 and count(distinct c.external_call_id) = 2
                      and bool_and(public.zella_digits(b.contact_number) = public.zella_digits(c.from_number))
                 from public.callbacks b join public.calls c on c.id = b.call_id
                where c.external_call_id in ('zt-call-o1', 'zt-call-o2') and b.reason in ('needs_human', 'transfer_failed') and b.status not in ('completed', 'cancelled', 'needs_review')) end,
    'the follow up was not queued';

  -- review 6200608422: a refused transfer never overwrites an open emergency callback's summary or call. A's caller
  -- reported an emergency on zt-call-a3 (callback "EMERGENCY - Smoke in the hall", urgent); the same caller then asks
  -- for a person, on that call and on a new one: the emergency callback keeps its words, call and priority, and the
  -- request is added as a note
  r := public.zella_ai_voice('zt-call-a3', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"reason": "customer_requests_human", "phone": "+15555550105"}');
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f2000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-call-a5', '+15555550105');
  r := public.zella_ai_voice('zt-call-a5', 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"reason": "customer_requests_human", "phone": "+15555550105"}');
  assert r ->> 'status' = 'no_one_available', 'a5: ' || r::text;
  assert (select count(*) from public.callbacks where business_id = 'f2000000-0000-0000-0000-00000000000a' and public.zella_digits(contact_number) = public.zella_digits('+15555550105')
            and reason = 'needs_human' and status not in ('completed', 'cancelled')) = 1, 'more than one open hand over callback for the emergency caller';
  assert exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id
                  where b.business_id = 'f2000000-0000-0000-0000-00000000000a' and public.zella_digits(b.contact_number) = public.zella_digits('+15555550105')
                    and c.external_call_id = 'zt-call-a3' and b.summary like 'EMERGENCY - Smoke in the hall%' and b.priority = 'urgent'),
    'the emergency callback lost its summary, call or priority: ' || (select coalesce(summary, 'null') || ' / ' || priority from public.callbacks
       where business_id = 'f2000000-0000-0000-0000-00000000000a' and public.zella_digits(contact_number) = public.zella_digits('+15555550105') limit 1);
  assert exists (select 1 from public.callbacks where business_id = 'f2000000-0000-0000-0000-00000000000a' and public.zella_digits(contact_number) = public.zella_digits('+15555550105')
                   and note like '%asked for a person%'), 'the hand over request was not added as a note';

  -- review 6200608422: a late emergency action never replaces an outcome the provider already reported (F passes
  -- calls to a person; its emergency would set the call up for a transfer)
  insert into public.calls (business_id, direction, status, external_call_id, from_number, transfer_status) values
    ('f2000000-0000-0000-0000-00000000000f', 'inbound', 'answered', 'zt-call-f3', '+15555550136', 'connected'),
    ('f2000000-0000-0000-0000-00000000000f', 'inbound', 'answered', 'zt-call-f4', '+15555550137', 'failed');
  r := public.zella_ai_voice('zt-call-f3', 'f2000000-0000-0000-0000-00000000000f', 'emergency', '{"phone": "+15555550136", "caller_number": "+15555550136", "summary": "Gas smell"}');
  r := public.zella_ai_voice('zt-call-f4', 'f2000000-0000-0000-0000-00000000000f', 'emergency', '{"phone": "+15555550137", "caller_number": "+15555550137", "summary": "Gas smell"}');
  assert (select string_agg(external_call_id || '=' || transfer_status, ',' order by external_call_id) from public.calls where external_call_id in ('zt-call-f3', 'zt-call-f4'))
         = 'zt-call-f3=connected,zt-call-f4=failed', 'a late emergency replaced a reported outcome: '
         || (select string_agg(external_call_id || '=' || coalesce(transfer_status, 'null'), ',') from public.calls where external_call_id in ('zt-call-f3', 'zt-call-f4'));
  -- control: a call with no outcome yet is still set up for the transfer
  r := public.zella_ai_voice('zt-call-f5', 'f2000000-0000-0000-0000-00000000000f', 'emergency', '{"phone": "+15555550138", "caller_number": "+15555550138", "summary": "Gas smell"}');
  assert exists (select 1 from public.calls where external_call_id = 'zt-call-f5' and transfer_status = 'attempted'), 'an emergency with no outcome yet was not set up for the transfer';

  -- B's message goes through
  r := public.zella_ai_voice(null, 'f2000000-0000-0000-0000-00000000000b', 'message', '{"phone": "+15555550101", "message": "Call me"}');
  assert coalesce(r ->> 'status', '') <> 'not_available', 'B refused: ' || r::text;
  assert exists (select 1 from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000b' and kind = 'message'), 'B''s message not recorded';
end $$;
-- signed in people can't ask the policy directly
set local role authenticated;
do $$ begin
  begin perform public.zella_tool_refusal('f2000000-0000-0000-0000-00000000000a', 'take_message'); raise exception 'a browser called the policy';
  exception when insufficient_privilege then null; end;
  -- the screens may ask whether emergencies are always on (it says nothing about any business)
  assert public.zella_emergencies_always_on(), 'a signed in person can''t ask';
end $$;
reset role;
select 'PASS one tool policy for the Brain and the legacy actions; emergencies never refused, not even by turning emergency handling off; other business unaffected';
rollback;
