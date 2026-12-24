-- Zella Voice: the list of models the voice provider offers comes from platform settings, not from code (AI-19, REL-11;
-- owner order of 5 Dec 2026, "remove where the name exist, where ever").
-- Before: zella_assistant_config checked voice_llm_model against a list of model ids written in its own body (the last
-- model ids left in production's functions; sql/zella_model_defaults.sql removed the fallbacks). After: the list is the
-- platform setting voice_llm_vapi_models, a JSON array of model ids, kept by the owner as configuration data.
--   - A model on the list: accepted, exactly as before.
--   - A model not on the list, or no model: the same problem as before ("voice_llm_model ... is not in Vapi's Anthropic
--     model list"), so the assistant is not sent.
--   - The list missing, empty, not an array, or with any element that is not a string model id (letters, digits, dot,
--     dash, underscore, colon; checked each time the function reads it, so a later bad edit of the setting is caught):
--     a new problem, "voice_llm_vapi_models is not set or not valid (a JSON array of the model ids the voice provider
--     offers)", and ready_to_send is false. It fails closed: never a list that lets any model through.
-- Nothing else in the function changes. Scope: only the AI language model list. The function still writes its speech
-- catalogs (transcriber models and languages, text to speech models, checked provider names); moving those to settings
-- is a separate AI-19 change (docs/MEMORY.md, open problems). Who can do what after it: unchanged (service_role only).
-- This file names no model: the body is patched with patterns, and production's definition is kept in
-- zella_function_archive (server only) for the exact rollback.
-- Before applying: the owner adds the platform setting voice_llm_vapi_models (configuration data, the ids the function
-- lists today, read from production) and runs the read only check tests/voice_model_list/pre_apply_check.sql; every
-- column must be true. The file checks the same and refuses otherwise:
--   SETTING_MISSING   voice_llm_vapi_models is missing, or not a non-empty JSON array of model ids; or voice_llm_model
--                     is missing, JSON null or blank
--   SETTING_MISMATCH  the voice_llm_model in use is not on that list (the assistant would stop being ready)
-- Version guard (DB-3): zella_assistant_config must be production's version (md5 of pg_get_functiondef, the version
-- sql/zella_recording_per_plan.sql and then sql/zella_business_ai_model.sql made, both applied; this file, never applied, was
-- brought up to it on 23 Dec 2026, its edit unchanged: a business's own model is checked against the same list) or this file's; anything else stops
-- with VERSION_MISMATCH and nothing changes. Read committed and the zella_schema_change lock first. Safe to run twice.
-- Not applied: production needs the owner's approval (NN-4).
-- Verify: select public.zella_assistant_config(id) -> 'problems' from public.businesses limit 5; (no new problem)
-- Rollback: sql/rollback/zella_voice_model_list_rollback.sql. Tests: tests/voice_model_list/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  sig constant text := 'public.zella_assistant_config(uuid)';
  v_prod constant text := '6d603e06934a166a52d2d3be94b254ea';
  v_mine constant text := '2762d5fcc3bf27ede5652f1e71171d46';
  -- the written list and its comment line (any ids; nothing here names one)
  p_list constant text := $r$  -- Vapi's Anthropic model list in [^\n]*\n  v_vapi_models text\[\] := array\[[^;]*\];$r$;
  r_list constant text := $r$  -- the voice provider's model list: the platform setting voice_llm_vapi_models, a JSON array of model ids (AI-19),
  -- checked each time it is read: any element that is not a string model id makes the whole list not valid (null)
  v_vapi_models text[] := (select case when count(*) > 0 and bool_and(jsonb_typeof(e) = 'string' and (e #>> '{}') ~ '^[A-Za-z0-9][A-Za-z0-9._:-]{0,99}$') then array_agg(e #>> '{}') end
    from jsonb_array_elements(case when jsonb_typeof(public.zella_setting('voice_llm_vapi_models', 'null'::jsonb)) = 'array' then public.zella_setting('voice_llm_vapi_models', 'null'::jsonb) end) e);$r$;
  p_check constant text := $r$  elsif v_model is null or not (v_model = any (v_vapi_models)) then$r$;
  r_check constant text := $r$  elsif v_vapi_models is null then v_problems := v_problems || 'voice_llm_vapi_models is not set or not valid (a JSON array of the model ids the voice provider offers)'::text;
  elsif v_model is null or not (v_model = any (v_vapi_models)) then$r$;
  d text; v_new text; v_list jsonb; v_model text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive or platform_settings is missing';
  end if;
  if to_regprocedure(sig) is null then raise exception 'VERSION_MISMATCH: % is missing', sig; end if;
  d := pg_get_functiondef(to_regprocedure(sig));
  if md5(d) = v_mine then return; end if;
  if md5(d) <> v_prod then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written against (production''s or this file''s)', sig;
  end if;
  -- the settings it will read must be there first (read only)
  select value into v_list from public.platform_settings where key = 'voice_llm_vapi_models';
  if v_list is null or jsonb_typeof(v_list) <> 'array'
     or not exists (select 1 from jsonb_array_elements_text(v_list) x where btrim(x) <> '')
     or exists (select 1 from jsonb_array_elements(v_list) e where jsonb_typeof(e) <> 'string' or (e #>> '{}') !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{0,99}$') then
    raise exception 'SETTING_MISSING: add the platform setting voice_llm_vapi_models (a JSON array of model ids) first; nothing changed';
  end if;
  v_model := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');
  if v_model is null then
    raise exception 'SETTING_MISSING: the platform setting voice_llm_model is missing or blank; set the model in use first; nothing changed';
  end if;
  if not exists (select 1 from jsonb_array_elements_text(v_list) x where x = v_model) then
    raise exception 'SETTING_MISMATCH: the voice_llm_model in use is not on voice_llm_vapi_models; nothing changed';
  end if;
  if exists (select 1 from public.zella_function_archive where migration = 'zella_voice_model_list' and signature = sig and definition_md5 <> v_prod) then
    raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', sig;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_voice_model_list', sig, d, md5(d)) on conflict (migration, signature) do nothing;
  if regexp_count(d, p_list) <> 1 then raise exception 'VERSION_MISMATCH: % does not hold the written model list once', sig; end if;
  if (length(d) - length(replace(d, p_check, ''))) / length(p_check) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not hold the model check once', sig;
  end if;
  v_new := replace(regexp_replace(d, p_list, replace(r_list, '\', '\\')), p_check, r_check);
  execute v_new;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> v_mine then
    raise exception 'VERSION_MISMATCH: % patched to an unexpected version %', sig, md5(pg_get_functiondef(to_regprocedure(sig)));
  end if;
end $$;
commit;
