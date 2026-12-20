-- applies: sql/zella_provider_deletions_assistant.sql sql/zella_dedicated_receptionist.sql sql/zella_assistant_sync_queue.sql sql/zella_dedicated_receptionist_calls.sql sql/zella_dedicated_receptionist_outbound.sql
-- D-276 spec §8.1 "A outgoing callback": A's own assistant and one of A's own numbers; never B's number (even when
-- asked to prefer it), never the shared assistant; B's outgoing calls get B's. No member of A or B can call it.
insert into public.platform_settings (key, value) values
  ('vapi_server_url', '"https://zella.test/functions/v1/voice-rules"'), ('vapi_credential_id', '"test-credential"'), ('voice_tts_voice_id', '"test-voice"'),
  ('voice_llm_model', to_jsonb((regexp_match(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure), 'v_vapi_models text\[\] := array\[''([^'']+)'''))[1])),
  ('calls_live', 'true'), ('vapi_assistant_id', '"zti-shared-outbound"'), ('vapi_phone_number_id', '"zti-shared-number"')
on conflict (key) do update set value = excluded.value;
update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live';
update public.platform_settings set value = '{"mode": "pilot", "business_ids": ["7e000000-0000-4000-8000-00000000000a", "7e000000-0000-4000-8000-00000000000b"]}' where key = 'dedicated_receptionist_scope';
insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id, synced_hash, synced_generation, desired_generation)
select b, 'active', 'in_sync', id, public.zella_assistant_desired(b) ->> 'hash', 1, 1
  from (values ('7e000000-0000-4000-8000-00000000000a'::uuid, 'zti-out-asst-a'), ('7e000000-0000-4000-8000-00000000000b'::uuid, 'zti-out-asst-b')) v(b, id);
do $$
declare a jsonb; b jsonb;
begin
  a := public.zella_call_config('7e000000-0000-4000-8000-00000000000a', '+15555550112');   -- asked to prefer B's number
  b := public.zella_call_config('7e000000-0000-4000-8000-00000000000b', null);
  assert a ->> 'assistant_id' = 'zti-out-asst-a' and a ->> 'phone_number_id' = 'zti-suite-vapi-a' and (a ->> 'live')::boolean, format('A: %s', a);
  assert a::text not like '%zti-shared%' and a::text not like '%zti-suite-vapi-b%' and a::text not like '%zti-out-asst-b%', format('nothing of B or shared in A: %s', a);
  assert b ->> 'assistant_id' = 'zti-out-asst-b' and b ->> 'phone_number_id' = 'zti-suite-vapi-b' and b::text not like '%zti-out-asst-a%', format('B: %s', b);
end $$;
set local role authenticated;
do $$
declare who text;
begin
  foreach who in array array['a1', 'a2', 'a3', 'a4', 'a5', 'b1'] loop
    perform pg_temp.zti_as(('7e000000-0000-4000-8000-0000000000' || who)::uuid);
    begin
      perform public.zella_call_config('7e000000-0000-4000-8000-00000000000b', null);
      raise exception '% called zella_call_config', who;
    exception when insufficient_privilege then null; end;
  end loop;
end $$;
reset role;
select 'PASS D-276 outgoing calls: A''s go out on A''s own assistant and number (never B''s number, even preferred, never the shared assistant); B''s on B''s; no member of A or B can read the config';
