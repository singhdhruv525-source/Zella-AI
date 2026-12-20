-- applies: sql/zella_provider_deletions_assistant.sql sql/zella_dedicated_receptionist.sql sql/zella_assistant_sync_queue.sql sql/zella_dedicated_receptionist_calls.sql
-- D-276 spec §8.1: a call to A's number gets A's saved id and only A's variables (A's notices, A's closures), never
-- B's id, hash or notices; B's call gets B's; C (not in the pilot) gets its own assistant built per call; no member of
-- A (any role) can read the parts or the saved answer.
insert into public.platform_settings (key, value) values
  ('vapi_server_url', '"https://zella.test/functions/v1/voice-rules"'), ('vapi_credential_id', '"test-credential"'), ('voice_tts_voice_id', '"test-voice"'),
  ('voice_llm_model', to_jsonb((regexp_match(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure), 'v_vapi_models text\[\] := array\[''([^'']+)'''))[1]))
on conflict (key) do update set value = excluded.value;
update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live';
update public.platform_settings set value = '{"mode": "pilot", "business_ids": ["7e000000-0000-4000-8000-00000000000a", "7e000000-0000-4000-8000-00000000000b"]}' where key = 'dedicated_receptionist_scope';
insert into public.live_notices (business_id, kind, message, ends_at) values
  ('7e000000-0000-4000-8000-00000000000a', 'closing_early', 'A closes at three today.', now() + interval '1 day'),
  ('7e000000-0000-4000-8000-00000000000b', 'closing_early', 'B closes at noon today.', now() + interval '1 day');
insert into public.business_closures (business_id, starts_on, ends_on, label) values
  ('7e000000-0000-4000-8000-00000000000b', current_date + 1, current_date + 1, 'B stocktake');
insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id, synced_hash, synced_generation, desired_generation)
select b, 'active', 'in_sync', id, public.zella_assistant_desired(b) ->> 'hash', 1, 1
  from (values ('7e000000-0000-4000-8000-00000000000a'::uuid, '0a000000-0000-4000-8000-00000000000a'),
               ('7e000000-0000-4000-8000-00000000000b'::uuid, '0b000000-0000-4000-8000-00000000000b')) v(b, id);
do $$
declare a jsonb; b jsonb; c jsonb;
begin
  a := public.zella_assistant_for_call('+15555550111', 'zti-suite-vapi-a', 'zti-dr-call-a');
  b := public.zella_assistant_for_call('+15555550112', 'zti-suite-vapi-b', 'zti-dr-call-b');
  c := public.zella_assistant_for_call('+15555550113', 'zti-suite-vapi-c', 'zti-dr-call-c');
  assert a ->> 'assistant_id' = '0a000000-0000-4000-8000-00000000000a' and not a ? 'assistant', format('A saved: %s', a);
  assert a #>> '{variables,zella_notices}' like '%A closes at three%' and a::text not like '%B closes%' and a::text not like '%B stocktake%'
     and a::text not like '%0b000000%', format('A holds only A: %s', a);
  assert a ->> 'config_hash' = (select synced_hash from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000a')
     and a ->> 'config_hash' <> (select synced_hash from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000b'), 'A''s own hash';
  assert b ->> 'assistant_id' = '0b000000-0000-4000-8000-00000000000b' and b #>> '{variables,zella_closures}' like '%B stocktake%'
     and b::text not like '%A closes%', format('B saved: %s', b);
  assert c ? 'assistant' and not c ? 'assistant_id' and c::text not like '%0a000000%' and c::text not like '%0b000000%', 'C built';
  assert (select string_agg(provider_call_id || ':' || delivery_mode || ':' || coalesce(assistant_row = (select id from public.business_assistants x where x.business_id = d.business_id), false), ',' order by provider_call_id)
            from public.assistant_deliveries d where provider_call_id like 'zti-dr-call-%')
         = 'zti-dr-call-a:saved:true,zti-dr-call-b:saved:true,zti-dr-call-c:built:false', 'each delivery names its own business''s row';
end $$;
set local role authenticated;
do $$
declare who text; f text;
begin
  foreach who in array array['a1', 'a2', 'a3', 'a4', 'a5', 'b1'] loop
    perform pg_temp.zti_as(('7e000000-0000-4000-8000-0000000000' || who)::uuid);
    foreach f in array array['zella_assistant_parts(''7e000000-0000-4000-8000-00000000000b'')',
                             'zella_assistant_saved_answer(''7e000000-0000-4000-8000-00000000000b'', ''x'')',
                             'zella_assistant_desired(''7e000000-0000-4000-8000-00000000000b'')'] loop
      begin
        execute 'select public.' || f;
        raise exception '% called %', who, f;
      exception when insufficient_privilege then null; end;
    end loop;
  end loop;
end $$;
reset role;
select 'PASS D-276 saved receptionist calls: A''s call gets A''s saved id and only A''s notices and closures, B''s gets B''s, C (not in the pilot) its own built assistant; no member of A or B reads the parts or the saved answer';
