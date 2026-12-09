-- Zella Voice: rollback of sql/zella_assistant_sync_queue.sql. Removes its six triggers and nineteen functions. Every
-- business_assistants row and event is kept: they belong to sql/zella_dedicated_receptionist.sql, whose own rollback
-- refuses while they exist. Turn dedicated_receptionist_live off first (with the switch off nothing is sent; this file
-- doesn't need it, since without the queue nothing can be claimed). Refuses (VERSION_MISMATCH) when a function isn't
-- the file's. Read committed only, under the zella_schema_change lock; 3 second lock wait. Safe to run twice.
-- Verify: tests/assistant_sync_queue/run.sh.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_assistant_stopped(uuid)', '51cdf9ee2c09aeb219d666d28890ce74'),
      ('public.zella_assistant_desired(uuid)', '85bf30f415748d011f2934dbcb5c3a49'),
      ('public.zella_assistant_event(public.business_assistants,text,integer,jsonb,uuid)', 'cd8b2d8c7911183eeab7575c16663143'),
      ('public.zella_assistant_backoff(integer)', '09e37c67b437e6625abb92a2a8a2e8d6'),
      ('public.zella_assistant_mark_wanted(uuid)', '1e0d7b7de888af6b721dc5fa263ab16e'),
      ('public.zella_assistant_mark_dirty(uuid,text)', '0e63d89c5a849d46a6d08adf404a0d3f'),
      ('public.zella_assistant_queue_deletion(uuid)', '9ee1b0e118a79ebc1d30249fa00dbe8a'),
      ('public.zella_assistant_retire(uuid,boolean)', '82d2ea0482ac911ddfdb2c3e7dd482e7'),
      ('public.zella_assistant_sync_claim(integer)', '8fe09ee45fd8939d8d6dded136c55011'),
      ('public.zella_assistant_sync_dispatch(uuid,uuid)', 'eff1a8bb08b552e57829fed7c1b79c86'),
      ('public.zella_assistant_sync_result(uuid,uuid,text,text,timestamp with time zone,text,integer,integer)', 'a37461cbcaa27d919cacc89a35a58da6'),
      ('public.zella_assistant_sync_sweep(integer)', '7d4ba7b0183a17d506ec8fc3121184b2'),
      ('public.zella_admin_business_assistant_requeue(uuid,text)', '0b74806ab9e70d0dd66f0d914ec7dd4d'),
      ('public.zella_assistant_on_publish()', 'e33921d305762e481725e68a27a5de95'),
      ('public.zella_assistant_on_knowledge()', '3ad76271d769ddce78e0eb6b39f4e740'),
      ('public.zella_assistant_on_business()', '465556b5c4cc3cd9cbc2775ed6dcfca7'),
      ('public.zella_assistant_on_business_delete()', 'a3eefe7330b0ffb534813d4fdd215be3'),
      ('public.zella_assistant_on_deletion_request()', '7609ff283f9e0ad2144ff8b06dbc4996'),
      ('public.zella_assistant_on_provider_deletion()', '92d9318ed2e9a127433a895744fb43d0')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not sql/zella_assistant_sync_queue.sql''s version; nothing was rolled back', f.sig;
    end if;
  end loop;
end $$;
drop trigger if exists zella_assistant_on_publish_trg on public.agent_config_versions;
drop trigger if exists zella_assistant_on_knowledge_trg on public.knowledge_items;
drop trigger if exists zella_assistant_on_business_trg on public.businesses;
drop trigger if exists zella_assistant_on_business_delete_trg on public.businesses;
drop trigger if exists zella_assistant_on_deletion_request_trg on public.business_deletion_requests;
drop trigger if exists zella_assistant_on_provider_deletion_trg on public.provider_deletions;
drop function if exists public.zella_assistant_on_publish();
drop function if exists public.zella_assistant_on_knowledge();
drop function if exists public.zella_assistant_on_business();
drop function if exists public.zella_assistant_on_business_delete();
drop function if exists public.zella_assistant_on_deletion_request();
drop function if exists public.zella_assistant_on_provider_deletion();
drop function if exists public.zella_admin_business_assistant_requeue(uuid, text);
drop function if exists public.zella_assistant_sync_sweep(integer);
drop function if exists public.zella_assistant_sync_result(uuid, uuid, text, text, timestamp with time zone, text, integer, integer);
drop function if exists public.zella_assistant_sync_dispatch(uuid, uuid);
drop function if exists public.zella_assistant_sync_claim(integer);
drop function if exists public.zella_assistant_retire(uuid, boolean);
drop function if exists public.zella_assistant_queue_deletion(uuid);
drop function if exists public.zella_assistant_mark_dirty(uuid, text);
drop function if exists public.zella_assistant_mark_wanted(uuid);
drop function if exists public.zella_assistant_backoff(integer);
drop function if exists public.zella_assistant_event(public.business_assistants, text, integer, jsonb, uuid);
drop function if exists public.zella_assistant_desired(uuid);
drop function if exists public.zella_assistant_stopped(uuid);
commit;
