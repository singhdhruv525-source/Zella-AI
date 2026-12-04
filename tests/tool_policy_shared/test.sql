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
  ('f3000000-0000-0000-0000-00000000000a', 'f2000000-0000-0000-0000-00000000000a', '{"disabled_tools": ["take_message", "transfer_to_human", "report_emergency"]}', '{"emergency_enabled": false}'),
  ('f3000000-0000-0000-0000-00000000000b', 'f2000000-0000-0000-0000-00000000000b', '{}', '{}');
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
  r := public.zella_ai_voice(null, 'f2000000-0000-0000-0000-00000000000a', 'transfer', '{"phone": "+15555550100"}');
  assert r ->> 'status' = 'not_available', 'legacy transfer A: ' || r::text;
  assert (select count(*) from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000a') = n, 'a refused action wrote a message';

  -- the legacy emergency action is never refused: it records the emergency
  r := public.zella_ai_voice(null, 'f2000000-0000-0000-0000-00000000000a', 'emergency', '{"phone": "+15555550100", "summary": "Water everywhere"}');
  assert coalesce(r ->> 'status', '') not in ('not_available', 'not_enabled'), 'legacy emergency refused: ' || r::text;
  assert exists (select 1 from public.call_messages where business_id = 'f2000000-0000-0000-0000-00000000000a' and kind = 'emergency' and message = 'Water everywhere'), 'the emergency was not recorded';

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
end $$;
reset role;
select 'PASS one tool policy for the Brain and the legacy actions; emergencies never refused, not even by turning emergency handling off; other business unaffected';
rollback;
