-- Test data only (never production). After the three-business fixture and tests/dedicated_receptionist/fixtures.sql:
-- the platform settings a receptionist needs to be sent, with fake values (SEC-4). The voice model is read from
-- zella_assistant_config's own allowed list at run time, so no model name is written here (AI-19, REL-11).
insert into public.platform_settings (key, value) values
  ('vapi_server_url', '"https://zella.test/functions/v1/voice-rules"'),
  ('vapi_credential_id', '"test-credential"'),
  -- production since D-335 takes only a Cartesia voice from its own list: its default stays there
  ('voice_tts_voice_id', case when exists (select 1 from pg_trigger where tgname = 'zella_voice_cartesia_only')
     then (select value from public.platform_settings where key = 'voice_tts_voice_id') else '"test-voice"' end),
  ('voice_llm_model', to_jsonb((regexp_match(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure), 'v_vapi_models text\[\] := array\[''([^'']+)'''))[1]))
on conflict (key) do update set value = excluded.value;
