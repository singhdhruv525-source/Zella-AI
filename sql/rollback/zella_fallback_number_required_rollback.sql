-- Zella Voice: undo sql/zella_fallback_number_required.sql exactly (D-131): drops the five zella_fallback_number_guard
-- triggers (business_invitations, businesses, business_phone_numbers, ai_agent_configs, ai_agents) and the three functions. No row is changed. A function
-- that isn't this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only,
-- under the zella_schema_change lock. Verify: tests/fallback_number_required/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_fallback_number(uuid,text)": "f83ffe2c7e5cba586e15d5a4a50ee22f",
    "public.zella_fallback_number_guard()": "f4fd1cfe7875707891ea5abf4248fd26",
    "public.zella_owner_invitation_give_back(uuid,timestamptz,timestamptz)": "b9d249f3a6a20e84eb705ea33a44ad21"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_fallback_number_required.sql installed', f.sig;
    end if;
  end loop;
end $$;
-- AI-12: these tables are read on the call path; wait at most 2 seconds for each lock, then stop with nothing changed
set local lock_timeout = '2s';
drop trigger if exists zella_fallback_number_guard on public.business_invitations;
drop trigger if exists zella_fallback_number_guard on public.businesses;
drop trigger if exists zella_fallback_number_guard on public.business_phone_numbers;
drop trigger if exists zella_fallback_number_guard on public.ai_agent_configs;
drop trigger if exists zella_fallback_number_guard on public.ai_agents;
drop function if exists public.zella_owner_invitation_give_back(uuid, timestamptz, timestamptz);
drop function if exists public.zella_fallback_number_guard();
drop function if exists public.zella_fallback_number(uuid, text);
commit;
