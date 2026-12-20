-- applies: sql/zella_provider_deletions_assistant.sql sql/zella_dedicated_receptionist.sql sql/zella_assistant_sync_queue.sql sql/zella_assistant_sync_worker.sql
-- D-276 spec §3.5, §3.6, §8.1: A's saved assistant is never deleted for B, nor B's for A. An assistant deletion whose
-- Vapi metadata names another business is refused (not_ours); the orphan sweep never queues an id a business's row
-- holds, whoever the metadata names; no member of A or B (any role) can call either function.
update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live';
insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id, synced_generation, desired_generation)
values ('7e000000-0000-4000-8000-00000000000a', 'active', 'in_sync', 'zti-vapi-asst-a', 1, 1),
       ('7e000000-0000-4000-8000-00000000000b', 'retired', 'pending', 'zti-vapi-asst-b', 1, 1);
insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, claim_seq)
values ('7e000000-0000-4000-8000-0000000000d1', 'vapi', 'assistant', 'zti-vapi-asst-b', '7e000000-0000-4000-8000-00000000000b', 'business_deletion', 'sending', 1);
do $$
declare v jsonb;
begin
  -- B's deletion, but the assistant at Vapi says it is A's: refused; with B's own metadata: let go
  assert public.zella_provider_deletion_assistant_check('7e000000-0000-4000-8000-0000000000d1', 1, '7e000000-0000-4000-8000-00000000000a') = 'not_ours', 'A''s metadata on B''s row';
  assert public.zella_provider_deletion_assistant_check('7e000000-0000-4000-8000-0000000000d1', 1, '7e000000-0000-4000-8000-00000000000b') = 'ok', 'B''s own';
  -- A's held id, whatever business the metadata names, is never an orphan
  v := public.zella_assistant_queue_orphans(jsonb_build_array(
         jsonb_build_object('vapi_id', 'zti-vapi-asst-a', 'business_id', '7e000000-0000-4000-8000-00000000000b', 'created_at', '2020-01-01T00:00:00Z'),
         jsonb_build_object('vapi_id', 'zti-vapi-asst-a', 'business_id', '7e000000-0000-4000-8000-00000000000a', 'created_at', '2020-01-01T00:00:00Z')));
  assert (v ->> 'kept')::int = 2 and (v ->> 'queued')::int = 0, format('A''s id kept: %s', v);
  assert not exists (select 1 from public.provider_deletions where external_id = 'zti-vapi-asst-a'), 'A''s assistant never queued';
end $$;
set local role authenticated;
do $$
declare who text; f text;
begin
  foreach who in array array['a1', 'a2', 'a3', 'a4', 'a5', 'b1'] loop
    perform pg_temp.zti_as(('7e000000-0000-4000-8000-0000000000' || who)::uuid);
    foreach f in array array['zella_assistant_queue_orphans(''[]'')',
                             'zella_provider_deletion_assistant_check(''7e000000-0000-4000-8000-0000000000d1'', 1, ''7e000000-0000-4000-8000-00000000000b'')'] loop
      begin
        execute 'select public.' || f;
        raise exception '% called %', who, f;
      exception when insufficient_privilege then null; end;
    end loop;
  end loop;
end $$;
reset role;
select 'PASS D-276 assistant deletions and the orphan sweep: B''s assistant isn''t deleted on A''s metadata, A''s held id is never an orphan; no member of A or B can call either function';
