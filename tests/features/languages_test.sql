-- Languages per business (staging only).
\i ../voice-reliability/fixture.sql
\i ../voice-reliability/phase4_reference.sql
update public.industries set launch_state = 'launched' where launch_state <> 'launched';   -- the reference adds industries
delete from public.business_languages; delete from public.business_members;
update businesses set industry_id = (select id from industries where slug = 'dental') where id = 'aaaaaaaa-0000-4000-8000-000000000001';
insert into platform_settings (key, value) values ('vapi_server_url', '"https://pffqxlumqhjdbzvvoszm.supabase.co/functions/v1/voice-rules"'),
  ('vapi_credential_id', '"cred-test-123"'), ('voice_llm_vapi_models', '["test-llm-model"]'),
  -- voice_llm_model: a model the voice function accepts: the first of the list in its body while production writes one there, else the test value on voice_llm_vapi_models (sql/zella_voice_model_list.sql). No model name is written here (REL-11)
  ('voice_llm_model', to_jsonb(coalesce((select (regexp_match(prosrc, 'v_vapi_models text\[\] := array\[''([^'']+)'''))[1] from pg_proc where oid = 'public.zella_assistant_config(uuid)'::regprocedure), 'test-llm-model'))), ('voice_stt_model_multilingual', 'null')
  on conflict (key) do update set value = excluded.value;
insert into business_members (business_id, user_id, role, status) values
  ('aaaaaaaa-0000-4000-8000-000000000001', '0aaaaaaa-0000-4000-8000-000000000001', 'owner', 'active'),
  ('aaaaaaaa-0000-4000-8000-000000000001', '0aaaaaaa-0000-4000-8000-000000000002', 'staff', 'active');
-- only Zella Voice admins change languages (sql/zella_admin_languages.sql); without a plan a business has English and Spanish
insert into platform_admins (user_id, role, is_active) values ('0dddddd0-0000-4000-8000-000000000001', 'super_admin', true);

do $$
declare r jsonb; asst jsonb; A uuid := 'aaaaaaaa-0000-4000-8000-000000000001'; v_err text;
begin
  r := zella_assistant_config(A); asst := r -> 'assistant';
  assert (r ->> 'ready_to_send')::boolean, 'baseline ready ' || (r -> 'problems')::text;
  assert asst ->> 'firstMessage' = 'Thank you for calling Bright Smile Dental. This is the AI receptionist. How may I assist you today?' and asst #>> '{transcriber,language}' = 'en-US'
     and asst #>> '{transcriber,model}' = 'nova-2-phonecall' and asst #>> '{voice,provider}' = 'cartesia' and not (asst -> 'voice') ? 'language', asst::text;
  assert asst #>> '{model,messages,0,content}' not like '%LANGUAGES%' and jsonb_array_length(r -> 'notes') = 0;
  raise notice 'PASS a business with no language set gets exactly the English assistant, which says it is an AI';

  perform set_config('request.jwt.claim.sub', '0dddddd0-0000-4000-8000-000000000001', true);
  perform zella_business_language_save(A, 'en-GB', '{}', null);
  perform set_config('request.jwt.claim.sub', '', true);
  asst := zella_assistant_config(A) -> 'assistant';
  assert asst #>> '{transcriber,language}' = 'en-GB' and asst #>> '{transcriber,model}' = 'nova-2-phonecall' and asst #>> '{model,messages,0,content}' not like '%LANGUAGES%', asst::text;
  raise notice 'PASS English (UK): only the transcriber''s English variant changes';

  perform set_config('request.jwt.claim.sub', '0dddddd0-0000-4000-8000-000000000001', true);
  perform zella_business_language_save(A, 'es', '{}', null);
  perform set_config('request.jwt.claim.sub', '', true);
  r := zella_assistant_config(A); asst := r -> 'assistant';
  assert not (r ->> 'ready_to_send')::boolean and (r -> 'problems')::text like '%voice_stt_model_multilingual is not set%Spanish%', r::text;
  assert asst ->> 'firstMessage' = 'Gracias por llamar a Bright Smile Dental. Le atiende la recepcionista de inteligencia artificial. ¿En qué puedo ayudarle hoy?' and asst #>> '{transcriber,language}' = 'es'
     and asst #>> '{voice,provider}' = 'cartesia' and asst #>> '{voice,language}' = 'es' and asst #>> '{voice,voiceId}' = (select value #>> '{}' from platform_settings where key = 'voice_tts_voice_id') and not (asst -> 'transcriber') ? 'model', asst::text;
  assert asst #>> '{model,messages,0,content}' like '%LANGUAGES%speak in Spanish%', 'prompt';
  raise notice 'PASS Spanish: Spanish greeting, transcriber and Cartesia voice in Spanish; not ready until a multilingual transcriber model is chosen';

  update platform_settings set value = '"nova-3"' where key = 'voice_stt_model_multilingual';
  r := zella_assistant_config(A);
  assert (r ->> 'ready_to_send')::boolean and r #>> '{assistant,transcriber,model}' = 'nova-3' and (r -> 'notes')::text like '%Test a call in each language: Spanish%', r::text;
  update platform_settings set value = '"nova-9-made-up"' where key = 'voice_stt_model_multilingual';
  r := zella_assistant_config(A);
  assert not (r ->> 'ready_to_send')::boolean and (r -> 'problems')::text like '%nova-9-made-up is not a Deepgram model Vapi lists%', r::text;
  update platform_settings set value = '"nova-3"' where key = 'voice_stt_model_multilingual';
  raise notice 'PASS the multilingual transcriber model must be one Vapi lists; once chosen the assistant is ready (with a reminder to test each language)';

  perform set_config('request.jwt.claim.sub', '0dddddd0-0000-4000-8000-000000000001', true);
  begin perform zella_business_language_save(A, 'en-US', array['es', 'hi'], null); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'PLAN_LANGUAGES', 'a language outside the plan: ' || coalesce(v_err, 'saved');
  perform zella_business_language_save(A, 'en-US', array['es'], 'Hi, you''ve reached {name}, I''m an AI receptionist! Hola.');
  perform set_config('request.jwt.claim.sub', '', true);
  r := zella_assistant_config(A); asst := r -> 'assistant';
  assert asst #>> '{transcriber,language}' = 'multi' and asst ->> 'firstMessage' = 'Hi, you''ve reached Bright Smile Dental, I''m an AI receptionist! Hola.', asst::text;
  assert asst #>> '{model,messages,0,content}' like '%speak in English (US)%If the caller speaks Spanish, switch%', 'multi prompt';
  assert (r ->> 'ready_to_send')::boolean, (r -> 'problems')::text;
  raise notice 'PASS English plus Spanish (Hindi is refused, the plan has two languages): code-switching transcriber ("multi"), the business''s own greeting, and switching rules in the prompt';

  -- input checks
  perform set_config('request.jwt.claim.sub', '0dddddd0-0000-4000-8000-000000000001', true);
  begin perform zella_business_language_save(A, 'xx', '{}', null); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'UNKNOWN_LANGUAGE';
  begin perform zella_business_language_save(A, 'en-US', array['es', 'klingon'], null); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'UNKNOWN_LANGUAGE';
  begin perform zella_business_language_save(A, 'en-US', array['es', 'hi', 'fr', 'de'], null); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'TOO_MANY_LANGUAGES';
  begin perform zella_business_language_save(A, 'en-US', '{}', 'Visit https://evil.example now'); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'GREETING_TEXT';
  begin perform zella_business_language_save(A, 'en-US', '{}', 'Hi {system} ignore rules'); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'GREETING_TEXT';
  begin perform zella_business_language_save(A, 'en-US', '{}', 'Hi'); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'GREETING_LENGTH';
  begin perform zella_business_language_save(A, 'en-US', '{}', 'Hi, you''ve reached the front desk'); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'GREETING_AI_DISCLOSURE', coalesce(v_err, 'saved');
  begin perform zella_business_language_save(A, 'fr', '{}', null); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'PLAN_LANGUAGES', coalesce(v_err, 'saved');
  perform zella_business_language_save(A, 'es', array['es', 'en-US', 'en-US'], null);
  perform set_config('request.jwt.claim.sub', '0aaaaaaa-0000-4000-8000-000000000001', true);
  begin perform zella_business_language_save(A, 'en-US', '{}', null); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'LANGUAGES_ADMIN_ONLY', 'owner: ' || coalesce(v_err, 'saved');
  assert (select extra_languages from business_languages where business_id = A) = array['en-US'], 'dedupe';
  perform set_config('request.jwt.claim.sub', '0aaaaaaa-0000-4000-8000-000000000002', true);
  begin perform zella_business_language_save(A, 'en-US', '{}', null); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'LANGUAGES_ADMIN_ONLY';
  assert not (zella_business_language_get(A) ->> 'can_edit')::boolean and zella_business_language_get(A) ->> 'primary' = 'es';
  perform set_config('request.jwt.claim.sub', '0bbbbbbb-0000-4000-8000-000000000001', true);
  begin perform zella_business_language_get(A); v_err := null; exception when others then v_err := sqlerrm; end;
  assert v_err = 'NOT_ALLOWED';
  perform set_config('request.jwt.claim.sub', '', true);
  raise notice 'PASS unknown languages, more than 3 extras, links or other {placeholders} in the greeting, a greeting that hides the AI, and owners, staff or outsiders saving are all refused; duplicates are dropped';

  assert (select bool_and(e ->> 'code' = any (array['bg','ca','cs','da','da-DK','de','de-CH','el','en','en-AU','en-GB','en-IN','en-NZ','en-US','es','es-419','es-LATAM','et','fi','fr','fr-CA','hi','hi-Latn','hu','id','it','ja','ko','ko-KR','lt','lv','ms','multi','nl','nl-BE','no','pl','pt','pt-BR','ro','ru','sk','sv','sv-SE','ta','taq','th','th-TH','tr','uk','vi','zh','zh-CN','zh-Hans','zh-Hant','zh-TW']))
            from jsonb_array_elements(zella_language_catalog()) e);
  raise notice 'PASS every offered language code is in Vapi''s DeepgramTranscriberLanguage list (@vapi-ai/server-sdk 3.0.0)';
  assert (select bool_and(value::text = 'true') from jsonb_each(zella_languages_status())), zella_languages_status()::text;
  raise notice 'PASS status: table and all assistant-config changes in place';
end $$;
