-- Zella Voice: one tool policy for the Brain and the legacy voice actions, and emergencies are never turned off
-- (owner decisions, 4 Dec 2026; replaces CodeRabbit PR #228; ARC-7, AI-4).
--
-- WHY: zella_ai_tool (the Brain's tools) refuses a tool the business switched off (ai_agent_configs disabled_tools),
-- a tool setup has turned off (zella_setup_disabled_tools) and bookings without the scheduling capability. The legacy
-- call_rules actions in zella_ai_voice (message, transfer) skipped that policy, so a business that switched off
-- messages or transfers still got them through the older path. And the policy itself let a business switch off
-- report_emergency, which AI-4 forbids: emergencies always reach emergency services and the on call alert.
-- WHAT:
--   1. zella_tool_refusal(p_business, p_tool): the Brain's existing checks, moved here unchanged (the same words), so
--      there is one implementation (ARC-7). It answers null when the tool may be used, otherwise the refusal
--      ({ok: false, status: not_available, say}). report_emergency is always allowed, whatever the business's settings.
--   2. zella_ai_tool calls it in place of its three inline checks, except for transfer_to_human: a refused transfer
--      goes on (after screening, confirmation and the idempotency key) to the legacy transfer action, so the Brain
--      marks the call and queues the callback too (owner decision, 4 Dec 2026: on every phone path).
--   3. zella_ai_voice: the legacy message action asks it (as take_message) after the call row is set up and after
--      caller screening, which still wins ("end the call" for a screened caller); a refused message writes nothing.
--      The transfer action asks it (as transfer_to_human) after its own checks (a claimed emergency goes to the
--      emergency action; a reason the business didn't tick is declined): a refused transfer connects nobody, the call
--      is marked for a person (an earlier 'attempted' transfer status is kept) and one high priority callback is queued
--      for a caller with a number (an open callback for that number is reused). The emergency and rules actions are
--      never refused by it.
--   4. zella_ai_voice's emergency action (also the Brain's report_emergency, which calls it) no longer depends on the
--      business setting escalation_rules.emergency_enabled: an emergency is always recorded, the owners alerted and an
--      urgent callback created (AI-4, owner 4 Dec 2026). The rules action's "use action emergency" line no longer
--      depends on it either.
--   5. zella_emergencies_always_on(): true, for signed in users; the CRM screens show "always on" only when it answers,
--      so they say what the server does before this file is applied, after it, and after its rollback (UX-1, NN-11).
-- VERSION GUARD (DB-3): both functions must be production's version (md5s below) or this file's; the helper absent
-- or this file's. Otherwise VERSION_MISMATCH and nothing changes. Both are archived first.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; server only (the voice webhooks and the Brain).
-- VERIFY: select public.zella_tool_refusal(<business>, 'report_emergency');  -- null for every business
-- TESTS: tests/tool_policy_shared/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_tool_policy_shared_rollback.sql restores both functions exactly and drops
-- the helper. DEPLOY: database only; it changes what the live receptionist may do, so the owner approves it and the
-- evaluation set runs first (AI-15, NN-4).
-- Rules: AI-4, AI-11, AI-15, ARC-2, ARC-7, NN-6, SEC-22, DB-1 to DB-4, QA-3.
begin;

do $$
declare f record; h text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_setup_disabled_tools(uuid)') is null
     or to_regprocedure('public.zella_capability_on(uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_ai_tool(text,uuid,text,jsonb,text)', '292cb59edd14074f69b90a74572ac16b', 'fa940bfd90e9e4844e7762950f52de48'),
      ('public.zella_ai_voice(text,uuid,text,jsonb)', '923639e65151324cdeb431e26367fea1', '8f1de03d63fc995c75204647a128b6db')) v(sig, prod, mine) loop
    h := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if h is null or h not in (f.prod, f.mine) then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', f.sig, h; end if;
    if h = f.prod then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_tool_policy_shared', f.sig, pg_get_functiondef(to_regprocedure(f.sig)), h) on conflict (migration, signature) do nothing;
    end if;
  end loop;
  if to_regprocedure('public.zella_tool_refusal(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_tool_refusal(uuid,text)'))) <> 'c7e41d16e3cb1bd89edd9436d34a730d' then
    raise exception 'VERSION_MISMATCH: a different zella_tool_refusal(uuid,text) already exists';
  end if;
  if to_regprocedure('public.zella_emergencies_always_on()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_emergencies_always_on()'))) <> 'db42a9faaea3d96ebdbb6cd6af751d18' then
    raise exception 'VERSION_MISMATCH: a different zella_emergencies_always_on() already exists';
  end if;
end $$;

create or replace function public.zella_tool_refusal(p_business uuid, p_tool text) returns jsonb
language plpgsql stable security definer set search_path = public as $function$
declare v_biz uuid := p_business; v_disabled jsonb;
begin
  -- AI-4: an emergency is never refused by a business's settings
  if p_tool = 'report_emergency' then return null; end if;
  select coalesce(c.business_context -> 'disabled_tools', '[]'::jsonb) into v_disabled
    from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id where a.business_id = v_biz and a.is_default limit 1;
  if v_disabled is not null and jsonb_typeof(v_disabled) = 'array' and v_disabled ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not use that. Offer to take a message instead.');
  end if;
  /* zella_setup_enforcement_tools */
  if public.zella_setup_disabled_tools(v_biz) ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', case when p_tool in ('check_availability', 'book_appointment')
      then 'The team handles bookings for this business. Offer to take a message so they can arrange a time.'
      else 'The team handles changes to appointments. Offer to take a message so they can help.' end);
  end if;
  /* zella_ai_caller_fixes_scheduling */
  if p_tool in ('check_availability', 'book_appointment', 'reschedule_appointment') and not public.zella_capability_on(v_biz, 'scheduling') then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not take bookings by phone. Offer to take a message for the team instead.');
  end if;
  return null;
end $function$;
revoke all on function public.zella_tool_refusal(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_tool_refusal(uuid, text) to service_role;

-- what the screens ask (UX-1): with this file applied, emergencies are always on; the function exists only while it is
-- (the rollback drops it, and the screens then show the business's own emergency setting again). It says nothing about
-- any business.
create or replace function public.zella_emergencies_always_on() returns boolean
language sql stable set search_path = '' as $$ select true $$;
revoke all on function public.zella_emergencies_always_on() from public, anon;
grant execute on function public.zella_emergencies_always_on() to authenticated, service_role;

do $$
declare d text;
begin
  d := pg_get_functiondef('public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure);
  if md5(d) <> 'fa940bfd90e9e4844e7762950f52de48' then
    if (length(d) - length(replace(d, $old$  select coalesce(c.business_context -> 'disabled_tools', '[]'::jsonb) into v_disabled
    from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id where a.business_id = v_biz and a.is_default limit 1;
  if v_disabled is not null and jsonb_typeof(v_disabled) = 'array' and v_disabled ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not use that. Offer to take a message instead.');
  end if;
  /* zella_setup_enforcement_tools */
  if public.zella_setup_disabled_tools(v_biz) ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', case when p_tool in ('check_availability', 'book_appointment')
      then 'The team handles bookings for this business. Offer to take a message so they can arrange a time.'
      else 'The team handles changes to appointments. Offer to take a message so they can help.' end);
  end if;
  /* zella_ai_caller_fixes_scheduling */
  if p_tool in ('check_availability', 'book_appointment', 'reschedule_appointment') and not public.zella_capability_on(v_biz, 'scheduling') then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not take bookings by phone. Offer to take a message for the team instead.');
  end if;
$old$, ''))) / length($old$  select coalesce(c.business_context -> 'disabled_tools', '[]'::jsonb) into v_disabled
    from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id where a.business_id = v_biz and a.is_default limit 1;
  if v_disabled is not null and jsonb_typeof(v_disabled) = 'array' and v_disabled ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not use that. Offer to take a message instead.');
  end if;
  /* zella_setup_enforcement_tools */
  if public.zella_setup_disabled_tools(v_biz) ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', case when p_tool in ('check_availability', 'book_appointment')
      then 'The team handles bookings for this business. Offer to take a message so they can arrange a time.'
      else 'The team handles changes to appointments. Offer to take a message so they can help.' end);
  end if;
  /* zella_ai_caller_fixes_scheduling */
  if p_tool in ('check_availability', 'book_appointment', 'reschedule_appointment') and not public.zella_capability_on(v_biz, 'scheduling') then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not take bookings by phone. Offer to take a message for the team instead.');
  end if;
$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_tool does not have the tool policy block exactly once';
    end if;
    execute replace(d, $old$  select coalesce(c.business_context -> 'disabled_tools', '[]'::jsonb) into v_disabled
    from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id where a.business_id = v_biz and a.is_default limit 1;
  if v_disabled is not null and jsonb_typeof(v_disabled) = 'array' and v_disabled ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not use that. Offer to take a message instead.');
  end if;
  /* zella_setup_enforcement_tools */
  if public.zella_setup_disabled_tools(v_biz) ? p_tool then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', case when p_tool in ('check_availability', 'book_appointment')
      then 'The team handles bookings for this business. Offer to take a message so they can arrange a time.'
      else 'The team handles changes to appointments. Offer to take a message so they can help.' end);
  end if;
  /* zella_ai_caller_fixes_scheduling */
  if p_tool in ('check_availability', 'book_appointment', 'reschedule_appointment') and not public.zella_capability_on(v_biz, 'scheduling') then
    return jsonb_build_object('ok', false, 'status', 'not_available', 'say', 'This business does not take bookings by phone. Offer to take a message for the team instead.');
  end if;
$old$, $new$  -- the business's tool policy, one place for the Brain and the legacy call_rules actions (zella_tool_policy_shared).
  -- A refused transfer is not answered here: it goes on to the legacy transfer action below, which runs the base checks
  -- and then marks the call for a person and queues one callback (owner decision, 4 Dec 2026: on every phone path).
  if p_tool <> 'transfer_to_human' and public.zella_tool_refusal(v_biz, p_tool) is not null then return public.zella_tool_refusal(v_biz, p_tool); end if;
$new$);
  end if;
  d := pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure);
  if md5(d) <> '8f1de03d63fc995c75204647a128b6db' then
    if (length(d) - length(replace(d, $old$  if p_action = 'rules' then
$old$, ''))) / length($old$  if p_action = 'rules' then
$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_voice does not have a part this file changes exactly once';
    end if;
    d := replace(d, $old$  if p_action = 'rules' then
$old$, $new$  -- zella_tool_policy_shared: the legacy actions follow the Brain's tool policy, after the call is set up and after the
  -- caller screening above (which wins). A refused message writes nothing. A refused transfer is handled inside the
  -- transfer action, after its own checks (below). Emergencies are never refused.
  if p_action = 'message' and public.zella_tool_refusal(v_biz, 'take_message') is not null then
    return public.zella_tool_refusal(v_biz, 'take_message');
  end if;
  if p_action = 'rules' then
$new$);
    if (length(d) - length(replace(d, $old$    if not v_em_on then
      return jsonb_build_object('ok', true, 'status', 'not_enabled', 'say', 'Emergency handling is not set up. Take a message instead and say the team will be told.');
    end if;
$old$, ''))) / length($old$    if not v_em_on then
      return jsonb_build_object('ok', true, 'status', 'not_enabled', 'say', 'Emergency handling is not set up. Take a message instead and say the team will be told.');
    end if;
$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_voice does not have a part this file changes exactly once';
    end if;
    d := replace(d, $old$    if not v_em_on then
      return jsonb_build_object('ok', true, 'status', 'not_enabled', 'say', 'Emergency handling is not set up. Take a message instead and say the team will be told.');
    end if;
$old$, $new$    -- zella_tool_policy_shared: AI-4, an emergency is always recorded and alerted; no business setting turns it off
$new$);
    if (length(d) - length(replace(d, $old$case when v_em_on and cardinality(v_keywords) > 0 then$old$, ''))) / length($old$case when v_em_on and cardinality(v_keywords) > 0 then$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_voice does not have a part this file changes exactly once';
    end if;
    d := replace(d, $old$case when v_em_on and cardinality(v_keywords) > 0 then$old$, $new$case when cardinality(v_keywords) > 0 then$new$);
    if (length(d) - length(replace(d, $old$    if v_transfer_on and v_number is not null then
$old$, ''))) / length($old$    if v_transfer_on and v_number is not null then
$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_voice does not have a part this file changes exactly once';
    end if;
    d := replace(d, $old$    if v_transfer_on and v_number is not null then
$old$, $new$    -- owner decision, 4 Dec 2026: an emergency never overrides a switched off "pass calls to a person" (the business's
    -- tool policy); the emergency is recorded and alerted above, the caller is told to call emergency services
    if v_transfer_on and v_number is not null and public.zella_tool_refusal(v_biz, 'transfer_to_human') is null then
$new$);
    if (length(d) - length(replace(d, $old$    if v_transfer_on and v_number is not null and (v_is_open or not v_hours_only) then
$old$, ''))) / length($old$    if v_transfer_on and v_number is not null and (v_is_open or not v_hours_only) then
$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_voice does not have a part this file changes exactly once';
    end if;
    d := replace(d, $old$    if v_transfer_on and v_number is not null and (v_is_open or not v_hours_only) then
$old$, $new$    -- zella_tool_policy_shared: the business switched transfers off (its tool policy). After the checks above (a claimed
    -- emergency, a reason the business didn't tick), nobody is connected: an earlier handoff state stays as it is
    -- ('attempted' is never overwritten), the call is marked for a person and one high priority callback is queued, as
    -- the "nobody available" step below does. The Brain's transfer_to_human comes here too (owner decision, 4 Dec 2026).
    if public.zella_tool_refusal(v_biz, 'transfer_to_human') is not null then
      if v_call.id is not null then
        update public.calls set needs_human = true,
               transfer_status = case when transfer_status = 'attempted' then transfer_status else 'no_one_available' end, updated_at = now()
         where id = v_call.id;
      end if;
      v_cphone := coalesce(nullif(trim(left(coalesce(v_args ->> 'phone', ''), 30)), ''), v_call.from_number);
      if public.zella_digits(v_cphone) is not null then
        perform public.zella_create_callback(v_biz, v_cphone, 'needs_human', 'high', left(coalesce(v_why, 'Caller asked for a person.'), 500), null, null, v_call.id, null, 'phone_assistant', null);
      end if;
      return jsonb_build_object('ok', true, 'status', 'no_one_available',
        'say', 'Nobody can take the call right now. Say sorry, tell the caller the team will call back' || coalesce(case when not v_is_open then ' when they open ' || v_next end, '') || ', and offer to take a message.');
    end if;
    if v_transfer_on and v_number is not null and (v_is_open or not v_hours_only) then
$new$);
    execute d;
  end if;
  if md5(pg_get_functiondef('public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure)) <> 'fa940bfd90e9e4844e7762950f52de48'
     or md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure)) <> '8f1de03d63fc995c75204647a128b6db' then
    raise exception 'PATCH_FAILED: zella_ai_tool or zella_ai_voice is not this file''s version';
  end if;
end $$;

commit;
