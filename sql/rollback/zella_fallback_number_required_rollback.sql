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
    "public.zella_fallback_number_guard()": "7a5ec0aa887cc9c3c2a2a2a791b0bb83",
    "public.zella_owner_invitation_give_back(uuid,timestamptz,timestamptz)": "5ef531c015fbe104674062ed1e430f1d"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_fallback_number_required.sql installed', f.sig;
    end if;
  end loop;
end $$;
-- the five triggers: absent, or exactly this file's (CodeAnt on #681): a trigger of the same name that was changed
-- since (another event set or function, or disabled, replica only or always) is never dropped silently
do $$
declare t record;
  trg constant jsonb := '{
    "business_invitations": "321f413387152192cd748d2f9d229d23",
    "businesses": "512d54e54907b5e2a1033efa320f5e3d",
    "business_phone_numbers": "2ab1ea446c19aa7d9df81b426502ee67",
    "ai_agents": "255b4be89e7cf83f50ad24e3a40b3eb8",
    "ai_agent_configs": "6a670d1dc02700c4da30cfce0d61629e"
  }';
begin
  for t in select key as tbl, value #>> '{}' as want from jsonb_each(trg) loop
    if exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.' || t.tbl) and g.tgname = 'zella_fallback_number_guard'
                 and (md5(pg_get_triggerdef(g.oid)) <> t.want or g.tgenabled <> 'O')) then
      -- tgenabled too: pg_get_triggerdef doesn't show a trigger disabled, replica only or always (CodeAnt round 3)
      raise exception 'ROLLBACK_DRIFT: the zella_fallback_number_guard trigger on public.% is not the one sql/zella_fallback_number_required.sql made', t.tbl;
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
