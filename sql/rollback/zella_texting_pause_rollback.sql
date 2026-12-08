-- Rollback of sql/zella_texting_pause.sql: drops the dispatch boundary guard on sms_messages, the four functions and
-- business_texting_pauses. Refuses (ROLLBACK_BLOCKED) while any pause row exists: it is the record of what was paused
-- and who switched it back on; roll forward instead. Refuses (ROLLBACK_DRIFT) if a function that file made has changed
-- since. Roll back sql/zella_email_texting_pause.sql first. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- sms_messages carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_texting_paused(uuid)": "1542ced84004b637cd754aa76278c55b",
    "public.zella_texting_pause_guard()": "f37304e165cec32fb729056a9e1d6360",
    "public.zella_admin_texting_pause(uuid,text)": "b68a6706a1ec9c027dff5a3631263e17",
    "public.zella_admin_texting_unpause(uuid,text)": "9011f52598529f709ff6ee990fd9fb31"
  }';
begin
  if to_regclass('public.business_texting_pauses') is null then return; end if;
  -- no row can be added between this check and the drop: writers wait until this transaction ends
  lock table public.business_texting_pauses in access exclusive mode;
  if exists (select 1 from public.business_texting_pauses) then
    raise exception 'ROLLBACK_BLOCKED: texting pauses are recorded; roll forward instead';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_texting_pause.sql made', s;
    end if;
  end loop;
end $$;
drop trigger if exists zella_texting_pause_guard on public.sms_messages;
drop function if exists public.zella_admin_texting_pause(uuid, text);
drop function if exists public.zella_admin_texting_unpause(uuid, text);
drop function if exists public.zella_texting_pause_guard();
drop function if exists public.zella_texting_paused(uuid);
drop table if exists public.business_texting_pauses;
commit;
