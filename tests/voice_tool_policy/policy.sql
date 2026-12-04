-- Synthetic fixtures in the isolated manifest build; verify policy and persistent effects.
begin;
do $$
declare
  biz uuid; other_biz uuid; agent uuid; call_id uuid; r jsonb; action text; tool text;
  payload jsonb := '{"caller_number":"+12025550111","phone":"+12025550111","message":"A test message","summary":"A test summary","reason":"customer_requests_human"}';
begin
  insert into public.businesses (name, onboarding_status) values ('Voice Policy Test', 'active') returning id into biz;
  insert into public.businesses (name, onboarding_status) values ('Other Voice Policy Test', 'active') returning id into other_biz;
  insert into public.ai_agents (business_id, name, agent_type, is_default)
    values (biz, 'Test receptionist', 'receptionist', true) returning id into agent;
  insert into public.ai_agent_configs (agent_id, escalation_rules) values
    (agent, '{"emergency_enabled":true,"transfer_enabled":true,"transfer_open_hours_only":false,"transfer_number":"+12025550112"}');
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
    values (biz, 'inbound', 'answered', 'voice-policy-existing', '+12025550111') returning id into call_id;

  for action, tool in values ('message', 'take_message'), ('emergency', 'report_emergency'), ('transfer', 'transfer_to_human') loop
    update public.ai_agent_configs set business_context = jsonb_build_object('disabled_tools', jsonb_build_array(tool))
      where agent_id = agent;
    r := public.zella_ai_voice('voice-policy-existing', other_biz, action, payload);
    assert r ->> 'ok' = 'false' and r ->> 'status' = 'not_available' and not (r ? 'transfer_number'),
      action || ': must use the existing call business policy';
    r := public.zella_ai_voice('voice-policy-new', biz, action, payload);
    assert r ->> 'status' = 'not_available', action || ': must use the resolved business policy before the call exists';
    assert public.zella_ai_tool('voice-policy-existing', biz, tool, payload) ->> 'status' = 'not_available',
      tool || ': the Brain dispatcher must still refuse the same disabled capability';
  end loop;
  assert not exists (select 1 from public.call_messages where business_id = biz);
  assert not exists (select 1 from public.callbacks where business_id = biz);
  assert not exists (select 1 from public.staff_notifications where business_id = biz and kind = 'emergency_call');
  assert not exists (select 1 from public.calls where external_call_id = 'voice-policy-new');
  assert (select transfer_approved_at is null and transfer_status is null and escalation_reason is null and not needs_human
            from public.calls where id = call_id);
  assert public.zella_ai_voice('voice-policy-existing', biz, 'rules', payload) ->> 'ok' = 'true';

  update public.ai_agent_configs set business_context = '{}' where agent_id = agent;
  assert public.zella_ai_voice('voice-policy-existing', biz, 'message', payload) ->> 'status' = 'message_saved';
  assert exists (select 1 from public.call_messages where business_id = biz and kind = 'message');
  assert exists (select 1 from public.callbacks where business_id = biz);
  assert public.zella_ai_voice('voice-policy-existing', biz, 'transfer', payload) ->> 'status' = 'transfer';
  assert (select transfer_approved_at is not null from public.calls where id = call_id);
  assert public.zella_ai_voice('voice-policy-existing', biz, 'emergency', payload) ->> 'status' = 'transfer';
  assert exists (select 1 from public.call_messages where business_id = biz and kind = 'emergency');
  assert exists (select 1 from public.staff_notifications where business_id = biz and kind = 'emergency_call');

  update public.ai_agent_configs set escalation_rules = '{"emergency_enabled":false,"transfer_enabled":false}'
    where agent_id = agent;
  assert public.zella_ai_voice('voice-policy-existing', biz, 'emergency', payload) ->> 'status' = 'not_enabled';
  assert public.zella_ai_voice('voice-policy-existing', biz, 'transfer', '{}') ->> 'status' = 'no_one_available';
  raise notice 'PASS disabled voice actions cause no writes; rules and enabled actions retain their behavior';
end $$;
rollback;
