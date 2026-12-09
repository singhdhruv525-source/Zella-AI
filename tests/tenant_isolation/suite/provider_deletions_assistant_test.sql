-- applies: sql/zella_provider_deletions_assistant.sql
-- D-276 §3.5: the deletion queue now takes Vapi assistants. Only the server queues them: no member of any business can
-- queue a deletion of another business's assistant (or its own), or read the queue.
insert into public.provider_deletions (business_id, provider, object_kind, external_id, reason) values
  ('7e000000-0000-4000-8000-00000000000b', 'vapi', 'assistant', 'zti-asst-of-b', 'business_deletion');
set local role authenticated;
do $$ declare r int; n int; begin
  for r in 1..5 loop
    perform pg_temp.zti_as(('7e000000-0000-4000-8000-0000000000a' || r)::uuid);
    begin
      insert into public.provider_deletions (business_id, provider, object_kind, external_id, reason)
      values ('7e000000-0000-4000-8000-00000000000b', 'vapi', 'assistant', 'zti-forged-' || r, 'orphan');
      raise exception 'A member % queued a deletion of B''s assistant', r;
    exception when insufficient_privilege then null; end;
    begin
      select count(*) into n from public.provider_deletions;
      if n > 0 then raise exception 'A member % read the deletion queue (% rows)', r, n; end if;
    exception when insufficient_privilege then null; end;
  end loop;
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.provider_deletions where object_kind = 'assistant') = 1, 'only the server''s row is queued';
end $$;
select 'PASS D-276 assistant deletions: no member of A (any role) can queue a deletion of B''s assistant or read the queue';
