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
--      marks the call and queues the callback too (owner decision, 4 Dec 2026: on every phone path). A stored result
--      is never handed back for a transfer the policy now refuses: the retry takes the same refusal path.
--   3. zella_ai_voice: the legacy message action asks it (as take_message) after the call row is set up and after
--      caller screening, which still wins ("end the call" for a screened caller); a refused message writes nothing.
--      The transfer action asks it (as transfer_to_human) after its own checks (a claimed emergency goes to the
--      emergency action; a reason the business didn't tick is declined): a refused transfer connects nobody, the call
--      is marked for a person (an earlier 'attempted', or an outcome the provider already reported, 'connected' or
--      'failed', is kept) and one high priority callback is queued
--      for a caller with a number (an open callback for that number is reused). The emergency and rules actions are
--      never refused by it.
--   4. zella_ai_voice's emergency action (also the Brain's report_emergency, which calls it) no longer depends on the
--      business setting escalation_rules.emergency_enabled: an emergency is always recorded, the owners alerted and an
--      urgent callback created (AI-4, owner 4 Dec 2026). The rules action's "use action emergency" line no longer
--      depends on it either.
--   5. zella_emergencies_always_on(): true, for signed in users; the CRM screens show "always on" only when it answers,
--      so they say what the server does before this file is applied, after it, and after its rollback (UX-1, NN-11).
--   6. zella_transfer_destination (the provider's last check before connecting): no destination while the policy
--      refuses transfer_to_human, whatever the call carries (an earlier approval, a stored result, the emergency
--      marker; owner decision D-81). With transfers on nothing changes: a closed business's emergency still tries the
--      on call person (owner decision D-83). Patches production's version or sql/zella_transfer_numbers_us.sql's
--      (built, not applied; apply that file first, it refuses after this one).
--   7. zella_create_callback: an open emergency callback keeps its words, its call (filled in only when it has none)
--      and its urgent priority when the same caller's later hand over request lands on it; the request is added as a
--      note, once. Patches production's version or sql/zella_contact_window.sql's (built, not applied; apply that file
--      first, it refuses after this one). The emergency action keeps an outcome the provider already reported
--      ('connected', 'failed') instead of writing 'attempted' over it.
-- VERSION GUARD (DB-3): every changed function must be a version this file was written for (md5s below) or this
-- file's; the helper absent or this file's. Otherwise VERSION_MISMATCH and nothing changes. All are archived first; on
-- a re-run, a function already this file's needs its archived original there, whole and its exact pair, else
-- VERSION_MISMATCH.
-- Owner decision D-258 (7 Dec 2026): production now has #678 (sql/zella_message_caller_match.sql) and #725
-- (sql/zella_callback_customer.sql), so zella_ai_voice may be cf2dacc9 and zella_create_callback da0bf254 (or 3a3e563f,
-- #725's on contact window's). Exact pairs: each becomes exactly what #678 and #725 make of this file's own versions
-- (zella_ai_voice 45d405b3; zella_create_callback 9285ad0b, 8786da22, the md5s #725 lists), checked after the edit, so
-- the caller match, the emergency's caller ID customer and the callback key stay. Their rollbacks refuse while this
-- file sits on top.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; server only (the voice webhooks and the Brain).
-- VERIFY: select public.zella_tool_refusal(<business>, 'report_emergency');  -- null for every business
-- TESTS: tests/tool_policy_shared/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_tool_policy_shared_rollback.sql restores the four functions exactly and drops
-- the helper. DEPLOY: database only; it changes what the live receptionist may do, so the owner approves it and the
-- evaluation set runs first (AI-15, NN-4).
-- Rules: AI-4, AI-11, AI-15, ARC-2, ARC-7, NN-6, SEC-22, DB-1 to DB-4, QA-3.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"), as #725, #731 and #732 do:
-- read committed, then the project's schema change lock, before the version check, so this file and #725's rollback (or
-- any other change to zella_ai_voice or zella_create_callback) never pass their checks together or wait on each other
-- in opposite orders (CodeAnt on #733)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record; h text; i integer;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_setup_disabled_tools(uuid)') is null
     or to_regprocedure('public.zella_capability_on(uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- exact pairs (owner decision D-258, 7 Dec 2026): the n-th version found becomes the n-th result. zella_ai_voice:
  -- production's before #678, or production's now (#678's sql/zella_message_caller_match.sql, then #725's
  -- sql/zella_callback_customer.sql, cf2dacc9), which becomes exactly what #678 and #725 make of this file's own
  -- version (45d405b3, the md5 #725 lists for it), so the caller match and the emergency's caller ID customer stay
  for f in select * from (values
      ('public.zella_ai_tool(text,uuid,text,jsonb,text)', array['292cb59edd14074f69b90a74572ac16b'], array['37fffd49bbc55c118fd5afd38aa9d464']),
      ('public.zella_ai_voice(text,uuid,text,jsonb)', array['923639e65151324cdeb431e26367fea1', 'cf2dacc9d7958f11191ad1307821428c'],
       array['d1b0fa83bce646e586692ad4d95a442b', '45d405b31af1e3115ab2bbabd7ca8296'])) v(sig, prod, mine) loop
    h := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if h is null or not (h = any (f.prod) or h = any (f.mine)) then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', f.sig, h; end if;
    -- already this file's (a re-run): its archived original must be there and whole (its text matches its checksum) and
    -- be the exact pair of the version found (the n-th result's n-th original, as the rollback requires), or the
    -- rollback would refuse later; otherwise nothing changes (CodeAnt and the backend review of #733)
    if h = any (f.mine) and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_tool_policy_shared'
         and a.signature = f.sig and md5(a.definition) = a.definition_md5 and a.definition_md5 = f.prod[array_position(f.mine, h)]) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its archived original is missing or changed; nothing changed', f.sig;
    end if;
    if h = any (f.prod) then
      -- an archived copy must be exactly the version found: its stored checksum and that of its own text (as #731)
      if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_tool_policy_shared' and a.signature = f.sig
                   and (a.definition_md5 <> h or md5(a.definition) <> a.definition_md5)) then
        raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', f.sig;
      end if;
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
declare d text; v_voice text;
begin
  d := pg_get_functiondef('public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure);
  if md5(d) <> '37fffd49bbc55c118fd5afd38aa9d464' then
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
    d := replace(d, $old$  select coalesce(c.business_context -> 'disabled_tools', '[]'::jsonb) into v_disabled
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
    if (length(d) - length(replace(d, $old$    if v_prev is not null then return v_prev || jsonb_build_object('repeated', true); end if;
$old$, ''))) / length($old$    if v_prev is not null then return v_prev || jsonb_build_object('repeated', true); end if;
$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_tool does not have its replay step exactly once';
    end if;
    execute replace(d, $old$    if v_prev is not null then return v_prev || jsonb_build_object('repeated', true); end if;
$old$, $new$    if v_prev is not null then
      -- zella_tool_policy_shared: a stored transfer is never handed back once the business switched transfers off; the
      -- retry gets the refusal path (call marked, one callback, never connected), as a new request does
      if p_tool = 'transfer_to_human' and public.zella_tool_refusal(v_biz, p_tool) is not null then
        return public.zella_ai_voice(p_provider_call_id, v_biz, 'transfer', v_args);
      end if;
      return v_prev || jsonb_build_object('repeated', true);
    end if;
$new$);
  end if;
  d := pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure);
  -- the result this version must become (exact pairs, checked below)
  v_voice := case md5(d) when '923639e65151324cdeb431e26367fea1' then 'd1b0fa83bce646e586692ad4d95a442b'
                         when 'cf2dacc9d7958f11191ad1307821428c' then '45d405b31af1e3115ab2bbabd7ca8296' else md5(d) end;
  if md5(d) not in ('d1b0fa83bce646e586692ad4d95a442b', '45d405b31af1e3115ab2bbabd7ca8296') then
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
    -- ('attempted', and an outcome the provider already reported, 'connected' or 'failed', are never overwritten), the
    -- call is marked for a person and one high priority callback is queued, as
    -- the "nobody available" step below does. The Brain's transfer_to_human comes here too (owner decision, 4 Dec 2026).
    if public.zella_tool_refusal(v_biz, 'transfer_to_human') is not null then
      if v_call.id is not null then
        update public.calls set needs_human = true,
               transfer_status = case when transfer_status in ('attempted', 'connected', 'failed') then transfer_status else 'no_one_available' end, updated_at = now()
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
    if (length(d) - length(replace(d, $old$      if v_call.id is not null then update public.calls set transfer_status = 'attempted', transfer_approved_at = now() where id = v_call.id; end if;
$old$, ''))) / length($old$      if v_call.id is not null then update public.calls set transfer_status = 'attempted', transfer_approved_at = now() where id = v_call.id; end if;
$old$) <> 1 then
      raise exception 'VERSION_MISMATCH: zella_ai_voice does not have a part this file changes exactly once';
    end if;
    d := replace(d, $old$      if v_call.id is not null then update public.calls set transfer_status = 'attempted', transfer_approved_at = now() where id = v_call.id; end if;
$old$, $new$      if v_call.id is not null then update public.calls set transfer_status = case when transfer_status in ('connected', 'failed') then transfer_status else 'attempted' end, transfer_approved_at = now() where id = v_call.id; end if;   -- zella_tool_policy_shared: an outcome the provider already reported stays
$new$);
    execute d;
  end if;
  if md5(pg_get_functiondef('public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure)) <> '37fffd49bbc55c118fd5afd38aa9d464'
     or md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure)) <> v_voice then
    raise exception 'PATCH_FAILED: zella_ai_tool or zella_ai_voice is not this file''s version';
  end if;
end $$;

-- zella_transfer_destination (the last check before a call is connected, asked by the phone provider): when the
-- business's tool policy refuses transfer_to_human, no destination is given, whatever else the call carries: an
-- earlier approval, a stored Brain result, or the emergency marker (owner decision D-81, 4 Dec 2026: an emergency is
-- never transferred while passing calls to a person is off). With transfers on nothing changes, so a closed business's
-- emergency still tries the on call person (owner decision D-83). Production's version or the one of
-- sql/zella_transfer_numbers_us.sql (built, not applied; apply that file first, it refuses after this one).
do $$
declare s constant text := 'public.zella_transfer_destination(text,text,text,text)'; d text; h text;
  o constant text := $o$  if not coalesce((v_rules ->> 'transfer_enabled')::boolean, true) then return v_refuse || jsonb_build_object('reason', 'transfer_off'); end if;
$o$;
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  if h in ('494efa7f173dd1bbb8598aa7fa09c76c', '0ea3527d90777272974bb2d83ec7eec6') then   -- already this file's
    -- a re-run: its archived original must be there, whole and its exact pair, as above (production's fdf4a4da became
    -- 494efa7f; sql/zella_transfer_numbers_us.sql's 9d3e7323 became 0ea3527d)
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_tool_policy_shared' and a.signature = s
                     and md5(a.definition) = a.definition_md5
                     and a.definition_md5 = case h when '494efa7f173dd1bbb8598aa7fa09c76c' then 'fdf4a4dabb2e55b1d82237c6be2deb9f' else '9d3e7323b6afb696564d1fbad550ed9d' end) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its archived original is missing or changed; nothing changed', s;
    end if;
    return;
  end if;
  if h not in ('fdf4a4dabb2e55b1d82237c6be2deb9f', '9d3e7323b6afb696564d1fbad550ed9d') then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, h;
  end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not have the part this file changes exactly once', s;
  end if;
  if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_tool_policy_shared' and a.signature = s
               and (a.definition_md5 <> h or md5(a.definition) <> a.definition_md5)) then
    raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_tool_policy_shared', s, d, h) on conflict (migration, signature) do nothing;
  execute replace(d, o, o || $n$  /* zella_tool_policy_shared: switched off by the business's tool policy, so never a destination (D-81) */
  if public.zella_tool_refusal(v_biz, 'transfer_to_human') is not null then return v_refuse || jsonb_build_object('reason', 'transfer_off'); end if;
$n$);
  if md5(pg_get_functiondef(s::regprocedure)) not in ('494efa7f173dd1bbb8598aa7fa09c76c', '0ea3527d90777272974bb2d83ec7eec6') then
    raise exception 'PATCH_FAILED: % is not this file''s version', s;
  end if;
end $$;

-- zella_create_callback: an open emergency callback (summary "EMERGENCY - ...", written by the emergency action) keeps its
-- words, its call and its urgent priority when the same caller's later hand over request lands on it (a refused
-- transfer, or the calls trigger when the call is marked for a person); the request is added as a note. Production's
-- version or the one of sql/zella_contact_window.sql (built, not applied; apply that file first, it refuses after this).
do $$
declare s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'; d text; h text; i integer;
  -- exact pairs, the n-th found becomes the n-th result: production's, contact window's, and (owner decision D-258) #725's
  -- on each (sql/zella_callback_customer.sql, applied 7 Dec 2026), which become #725's md5s for this file on them
  found constant text[] := array['f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8', 'da0bf254779526bd621399be81e823ed', '3a3e563f928e427288c628068d48d32d'];
  mine constant text[] := array['0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403', '9285ad0b3f7c8b23739b5e597fdc54fc', '8786da222d317e0da57ee11fd81ede69'];
  o constant text := $o$  do update set summary = coalesce(excluded.summary, callbacks.summary), priority = case when excluded.priority = 'urgent' or callbacks.priority = 'urgent' then 'urgent' when excluded.priority = 'high' or callbacks.priority = 'high' then 'high' else 'normal' end,
                call_id = coalesce(excluded.call_id, callbacks.call_id), updated_at = now()
$o$;
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  if h = any (mine) then   -- already this file's
    -- a re-run: its archived original must be there, whole and its exact pair (found[n] for mine[n]), as above
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_tool_policy_shared' and a.signature = s
                     and md5(a.definition) = a.definition_md5 and a.definition_md5 = found[array_position(mine, h)]) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its archived original is missing or changed; nothing changed', s;
    end if;
    return;
  end if;
  i := array_position(found, h);
  if i is null then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, h;
  end if;
  if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_tool_policy_shared' and a.signature = s
               and (a.definition_md5 <> h or md5(a.definition) <> a.definition_md5)) then
    raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', s;
  end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not have the part this file changes exactly once', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_tool_policy_shared', s, d, h) on conflict (migration, signature) do nothing;
  execute replace(d, o, $n$  do update set summary = case when callbacks.summary like 'EMERGENCY - %' and coalesce(excluded.summary, '') not like 'EMERGENCY - %' then callbacks.summary else coalesce(excluded.summary, callbacks.summary) end,
                priority = case when excluded.priority = 'urgent' or callbacks.priority = 'urgent' then 'urgent' when excluded.priority = 'high' or callbacks.priority = 'high' then 'high' else 'normal' end,
                call_id = case when callbacks.summary like 'EMERGENCY - %' and coalesce(excluded.summary, '') not like 'EMERGENCY - %' then coalesce(callbacks.call_id, excluded.call_id) else coalesce(excluded.call_id, callbacks.call_id) end,
                -- zella_tool_policy_shared: an open emergency callback keeps its words and its call (a call is filled
                -- in only when it has none); a later request from the same caller is added as a note, once
                note = case when callbacks.summary like 'EMERGENCY - %' and coalesce(excluded.summary, '') not like 'EMERGENCY - %'
                             and position('The caller also asked for a person.' in coalesce(callbacks.note, '')) = 0
                            then left(coalesce(callbacks.note || ' ', '') || 'The caller also asked for a person.', 1000) else callbacks.note end,
                updated_at = now()
$n$);
  if md5(pg_get_functiondef(s::regprocedure)) <> mine[i] then
    raise exception 'PATCH_FAILED: % is not this file''s version', s;
  end if;
end $$;

commit;
