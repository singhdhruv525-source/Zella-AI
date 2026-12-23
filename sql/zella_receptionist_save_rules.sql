-- Zella Voice: Create Business step 4 checks the receptionist's choices in the database (D-301; ARC-2/NN-6: the edge
-- function only filtered them, so anything else sent was stored).
--   zella_setup_save_receptionist (replaced): before anything is written,
--     - the receptionist's name is 1 to 80 characters (RECEPTIONIST_NAME_INVALID);
--     - the tone, the abilities and the hand over reasons are ones the screen offers (INVALID_INPUT);
--     - "Reply to text messages" can't be newly turned on while two-way AI texting is not built (COM-12,
--       CAPABILITY_NOT_AVAILABLE); a business that saved it before keeps it while it stays on (one does, 14 Dec 2026).
--     A transfer number outside the US was already refused (TRANSFER_NUMBER_NOT_ALLOWED) and still is. A refusal saves
--     nothing. Every saved receptionist passes these checks (production, read only, 14 Dec 2026).
-- Who can do what after it: unchanged (the save is still server only, for an admin with businesses.manage).
-- The replaced function must be exactly the version this file was written against, or already this file's; otherwise
-- VERSION_MISMATCH. It is archived first (zella_function_archive). Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4), together with the owner-provision-business deploy that
-- puts the new refusals in words. No data is changed. Verify: tests/receptionist_save_rules/run.sh.
-- Rollback: sql/rollback/zella_receptionist_save_rules_rollback.sql (exact; ROLLBACK_DRIFT if the save changed after this file).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)') is null
     or md5(pg_get_functiondef('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'::regprocedure)) not in ('229ea87210bc4f55d7db7eadd643b18c', '6149bb30edd2741db54425a83354cae9') then
    raise exception 'VERSION_MISMATCH: zella_setup_save_receptionist is missing or not the version this file was written against';
  end if;
end $$;

-- archive the replaced save (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_receptionist_save_rules', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = '229ea87210bc4f55d7db7eadd643b18c'
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_setup_save_receptionist(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_agent uuid; c public.ai_agent_configs;
  v_hash_before text; v_hash_after text; v_r jsonb; v_kb jsonb;
begin
  if jsonb_typeof(p_input -> 'knowledge') is distinct from 'object' or jsonb_typeof(p_input -> 'voice_config') is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  -- step 4's choices are checked here, before anything is written (D-301; ARC-2: the edge function only filtered them):
  -- the receptionist's name, a tone, abilities and hand over reasons the screen offers
  if coalesce(btrim(p_input ->> 'agent_name'), '') = '' or length(btrim(p_input ->> 'agent_name')) > 80 then raise exception 'RECEPTIONIST_NAME_INVALID'; end if;
  if coalesce(p_input ->> 'personality', '') not in ('professional', 'friendly', 'warm', 'casual', 'premium') then raise exception 'INVALID_INPUT'; end if;
  if jsonb_typeof(coalesce(p_input -> 'capabilities', '[]'::jsonb)) <> 'array'
     or exists (select 1 from jsonb_array_elements(coalesce(p_input -> 'capabilities', '[]'::jsonb)) cap(v)
                 where jsonb_typeof(cap.v) <> 'string' or cap.v #>> '{}' not in ('answer_questions', 'answer_calls', 'handle_sms', 'send_emails',
                   'book_appointments', 'reschedule_appointments', 'cancel_appointments', 'collect_customer_info', 'follow_up_leads', 'take_messages'))
     or jsonb_typeof(coalesce(p_input #> '{escalation,triggers}', '[]'::jsonb)) <> 'array'
     or exists (select 1 from jsonb_array_elements(coalesce(p_input #> '{escalation,triggers}', '[]'::jsonb)) trig(v)
                 where jsonb_typeof(trig.v) <> 'string' or trig.v #>> '{}' not in ('customer_requests_human', 'unknown_answer', 'upset_customer',
                   'emergency', 'sensitive_issue', 'complex_request', 'billing_question')) then
    raise exception 'INVALID_INPUT';
  end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select a.id into v_agent from public.ai_agents a where a.business_id = p_business_id and a.agent_type = 'receptionist'
   order by a.is_default desc nulls last, a.created_at limit 1;
  if v_agent is null then raise exception 'NO_RECEPTIONIST'; end if;
  -- Reply to text messages waits for two-way AI texting (COM-12): it can't be newly turned on; saved before, it is kept
  if coalesce(p_input -> 'capabilities', '[]'::jsonb) ? 'handle_sms'
     and not exists (select 1 from public.ai_agent_configs saved where saved.agent_id = v_agent and coalesce(saved.capabilities, '[]'::jsonb) ? 'handle_sms') then
    raise exception 'CAPABILITY_NOT_AVAILABLE';
  end if;
  select * into c from public.ai_agent_configs where agent_id = v_agent;
  -- what calls get now (zella_assistant_delivery_status's hash), before and after, for the audit row (COM-04)
  begin v_hash_before := md5((public.zella_assistant_config(p_business_id) -> 'assistant')::text); exception when others then v_hash_before := null; end;
  if jsonb_typeof(p_input -> 'language') = 'string' then
    v_r := public.zella_setup_language_apply(p_business_id, p_input ->> 'language', nullif(p_input ->> 'greeting', ''));
    if v_r ->> 'ok' = 'false' and v_r ->> 'reason' = 'PLAN_LANGUAGES' then
      raise exception 'PLAN_LANGUAGES' using detail = coalesce(v_r -> 'plan', 'null'::jsonb)::text;
    end if;   -- other refusals (the greeting) stay warnings of the live sync, as before
  end if;
  if coalesce((p_input #>> '{voice,changed}')::boolean, false) then
    v_r := public.zella_setup_voice_apply(p_business_id, nullif(p_input #>> '{voice,voice_id}', ''), v_actor);
    if v_r ->> 'ok' = 'false' then raise exception 'VOICE_REFUSED' using detail = coalesce(v_r ->> 'reason', 'UNKNOWN_VOICE'); end if;
  end if;
  update public.ai_agents set name = coalesce(nullif(p_input ->> 'agent_name', ''), 'AI Receptionist'), updated_at = now() where id = v_agent;
  if c.id is not null then
    update public.ai_agent_configs set personality = p_input ->> 'personality', tone = coalesce(p_input ->> 'tone', ''),
           capabilities = coalesce(p_input -> 'capabilities', '[]'::jsonb),
           knowledge_base = coalesce(knowledge_base, '{}'::jsonb) || (p_input -> 'knowledge'),
           escalation_rules = coalesce(escalation_rules, '{}'::jsonb) || coalesce(p_input -> 'escalation', '{}'::jsonb),
           appointment_rules = coalesce(appointment_rules, '{}'::jsonb) || coalesce(p_input -> 'appointment', '{}'::jsonb),
           voice_config = coalesce(voice_config, '{}'::jsonb) || (p_input -> 'voice_config'),
           business_context = coalesce(business_context, '{}'::jsonb) || jsonb_build_object('business_name', b.name, 'industry_id', b.industry_id, 'timezone', b.timezone),
           updated_at = now()
     where id = c.id
    returning knowledge_base into v_kb;
  else
    insert into public.ai_agent_configs (agent_id, business_id, personality, tone, capabilities, knowledge_base, escalation_rules, appointment_rules,
                                         voice_config, business_context, updated_at)
    values (v_agent, p_business_id, p_input ->> 'personality', coalesce(p_input ->> 'tone', ''), coalesce(p_input -> 'capabilities', '[]'::jsonb),
            p_input -> 'knowledge', coalesce(p_input -> 'escalation', '{}'::jsonb), coalesce(p_input -> 'appointment', '{}'::jsonb), p_input -> 'voice_config',
            jsonb_build_object('business_name', b.name, 'industry_id', b.industry_id, 'timezone', b.timezone), now())
    returning knowledge_base into v_kb;
  end if;
  begin v_hash_after := md5((public.zella_assistant_config(p_business_id) -> 'assistant')::text); exception when others then v_hash_after := null; end;
  perform public.zella_setup_save_done(p_business_id, 'receptionist', b.onboarding_status, 'ai_setup', v_actor, 'ai_receptionist.updated',
    jsonb_build_object('entity_type', 'ai_agent',
      'old_data', jsonb_build_object(
        'services', coalesce(jsonb_array_length(case when jsonb_typeof(c.knowledge_base -> 'services') = 'array' then c.knowledge_base -> 'services' end), 0),
        'faqs', coalesce(jsonb_array_length(case when jsonb_typeof(c.knowledge_base -> 'faqs') = 'array' then c.knowledge_base -> 'faqs' end), 0),
        'personality', c.personality, 'config_hash', v_hash_before),
      'new_data', jsonb_build_object(
        'services', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'services') = 'array' then v_kb -> 'services' end), 0),
        'faqs', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'faqs') = 'array' then v_kb -> 'faqs' end), 0),
        'personality', (select personality from public.ai_agent_configs where agent_id = v_agent), 'config_hash', v_hash_after)), p_context, 'receptionist');
  return jsonb_build_object('businessId', p_business_id,
    'services', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'services') = 'array' then v_kb -> 'services' end), 0),
    'faqs', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'faqs') = 'array' then v_kb -> 'faqs' end), 0),
    'configHash', v_hash_after);
end $function$;

-- the save is now exactly this file's (grants are unchanged: CREATE OR REPLACE keeps them)
do $$ begin
  if md5(pg_get_functiondef('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'::regprocedure)) <> '6149bb30edd2741db54425a83354cae9' then
    raise exception 'VERSION_MISMATCH: zella_setup_save_receptionist is not this file''s version after applying it';
  end if;
end $$;
commit;
