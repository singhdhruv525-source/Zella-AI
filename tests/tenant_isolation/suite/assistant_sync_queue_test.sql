-- applies: sql/zella_provider_deletions_assistant.sql sql/zella_dedicated_receptionist.sql sql/zella_assistant_sync_queue.sql
-- D-276 spec §8.1: the sync queue keeps A, B and C apart. B's knowledge approval marks only B; A's envelope carries
-- only A; another business's claim token changes nothing on A's row; a create answered with A's id is refused for B;
-- A suspended defers only A; A closed queues only A's own id; no member of A (any role) runs the worker functions.
insert into public.platform_settings (key, value) values
  ('vapi_server_url', '"https://zella.test/functions/v1/voice-rules"'), ('vapi_credential_id', '"test-credential"'), ('voice_tts_voice_id', '"test-voice"'),
  ('voice_llm_model', to_jsonb((regexp_match(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure), 'v_vapi_models text\[\] := array\[''([^'']+)'''))[1]))
on conflict (key) do update set value = excluded.value;
update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live';
update public.platform_settings set value = '{"mode": "all"}' where key = 'dedicated_receptionist_scope';
do $$
declare env jsonb; ea jsonb; eb jsonb; ga bigint; j jsonb;
begin
  assert (public.zella_assistant_mark_wanted('7e000000-0000-4000-8000-00000000000a') ->> 'ok')::boolean, 'A wanted';
  select desired_generation into ga from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000a';
  -- B approves a knowledge answer: only B gets a row and a dirty mark
  insert into public.knowledge_items (business_id, kind, title, answer, status)
  values ('7e000000-0000-4000-8000-00000000000b', 'faq', 'B parking', 'Valet parking.', 'ready');
  assert exists (select 1 from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000b'), 'B marked';
  assert not exists (select 1 from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000c'), 'C untouched';
  assert (select desired_generation from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000a') = ga, 'A''s generation unchanged';
  update public.business_assistants set next_attempt_at = now() - interval '1 second';
  env := public.zella_assistant_sync_claim(20);
  select e into ea from jsonb_array_elements(env) e where e ->> 'business_id' = '7e000000-0000-4000-8000-00000000000a';
  select e into eb from jsonb_array_elements(env) e where e ->> 'business_id' = '7e000000-0000-4000-8000-00000000000b';
  assert ea #>> '{payload,metadata,zella_business_id}' = '7e000000-0000-4000-8000-00000000000a'
     and ea #>> '{payload,metadata,business_id}' = '7e000000-0000-4000-8000-00000000000a'
     and position('7e000000-0000-4000-8000-00000000000b' in (ea -> 'payload')::text) = 0
     and position('Customer A' in (ea -> 'payload')::text) = 0, 'A''s envelope holds only A, no customer';
  -- B's claim token on A's row: nothing
  assert public.zella_assistant_sync_dispatch((ea ->> 'row_id')::uuid, (eb ->> 'claim_token')::uuid) ->> 'decision' = 'not_claimed', 'B''s token dispatches A';
  assert not (public.zella_assistant_sync_result((ea ->> 'row_id')::uuid, (eb ->> 'claim_token')::uuid, 'ok', 'zti-asst-forged', now(), 'e') ->> 'recorded')::boolean, 'B''s token records A';
  assert public.zella_assistant_sync_dispatch((ea ->> 'row_id')::uuid, (ea ->> 'claim_token')::uuid) ->> 'decision' = 'go', 'A go';
  assert public.zella_assistant_sync_dispatch((eb ->> 'row_id')::uuid, (eb ->> 'claim_token')::uuid) ->> 'decision' = 'go', 'B go';
  perform public.zella_assistant_sync_result((ea ->> 'row_id')::uuid, (ea ->> 'claim_token')::uuid, 'ok', 'zti-asst-a', now(), 'ea');
  -- B's create answered with A's id: refused for B, A untouched
  j := public.zella_assistant_sync_result((eb ->> 'row_id')::uuid, (eb ->> 'claim_token')::uuid, 'ok', 'zti-asst-a', now(), 'eb');
  assert (select sync || '|' || last_error_code from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000b') = 'failed|vapi_id_conflict', format('B forged: %s', j);
  assert (select vapi_assistant_id || '|' || sync from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000a') = 'zti-asst-a|in_sync', 'A kept';
  -- A suspended: only A deferred
  update public.businesses set suspended_at = now() where id = '7e000000-0000-4000-8000-00000000000a';
  update public.business_assistants set sync = 'pending', next_attempt_at = now() - interval '1 second';
  env := public.zella_assistant_sync_claim(20);
  assert not exists (select 1 from jsonb_array_elements(env) e where e ->> 'business_id' = '7e000000-0000-4000-8000-00000000000a'), 'A deferred';
  assert exists (select 1 from jsonb_array_elements(env) e where e ->> 'business_id' = '7e000000-0000-4000-8000-00000000000b'), 'B claimed';
  assert (select last_error_code from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000a') = 'business_stopped', 'A''s reason';
  -- A closed: only A's own id queued for deletion
  update public.businesses set cancelled_at = now() where id = '7e000000-0000-4000-8000-00000000000a';
  assert (select string_agg(external_id || ':' || business_id, ',') from public.provider_deletions where object_kind = 'assistant')
         = 'zti-asst-a:7e000000-0000-4000-8000-00000000000a', 'only A''s id queued';
  assert (select lifecycle from public.business_assistants where business_id = '7e000000-0000-4000-8000-00000000000b') = 'wanted', 'B not retired';
end $$;
set local role authenticated;
do $$
declare who text; f text;
begin
  foreach who in array array['a1', 'a2', 'a3', 'a4', 'a5', 'b1'] loop
    perform pg_temp.zti_as(('7e000000-0000-4000-8000-0000000000' || who)::uuid);
    foreach f in array array['zella_assistant_sync_claim(20)', 'zella_assistant_mark_dirty(''7e000000-0000-4000-8000-00000000000b'', ''x'')',
                             'zella_assistant_mark_wanted(''7e000000-0000-4000-8000-00000000000b'')', 'zella_assistant_sync_sweep(10)',
                             'zella_assistant_sync_dispatch(''7e000000-0000-4000-8000-00000000000b'', ''7e000000-0000-4000-8000-00000000000b'')',
                             'zella_assistant_sync_result(''7e000000-0000-4000-8000-00000000000b'', ''7e000000-0000-4000-8000-00000000000b'', ''ok'')'] loop
      begin
        execute 'select public.' || f;
        raise exception '% called %', who, f;
      exception when insufficient_privilege then null; end;
    end loop;
    begin
      perform public.zella_admin_business_assistant_requeue('7e000000-0000-4000-8000-00000000000b', 'take it over');
      raise exception '% requeued B', who;
    exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if; end;
  end loop;
end $$;
reset role;
select 'PASS D-276 sync queue: B''s approval marks only B; A''s envelope holds only A; B''s claim token changes nothing on A; a create answered with A''s id is refused for B; A suspended defers only A; A closed queues only A''s id; no member of A or B runs the worker or requeue';
