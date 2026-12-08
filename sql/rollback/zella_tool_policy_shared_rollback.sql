-- Undoes sql/zella_tool_policy_shared.sql exactly: zella_ai_tool and zella_ai_voice come back from
-- zella_function_archive (the version that file found, as an exact pair: production's, or production's with #678 and
-- #725, owner decision D-258) with their grants, zella_transfer_destination comes back to the version it
-- replaced (production's, or sql/zella_transfer_numbers_us.sql's), zella_create_callback likewise (production's, or
-- sql/zella_contact_window.sql's, or #725's on either; the archived copy must be the one the current version was made
-- from), and zella_tool_refusal and zella_emergencies_always_on
-- are dropped (the CRM screens then show the business's own emergency setting again). After it a business
-- can again switch off report_emergency for the Brain, and the legacy message and transfer actions skip the policy.
-- It waits (ROLLBACK_BLOCKED, nothing changed) while an emergency call is still in progress for a business whose old
-- emergency setting is off. Each must be the migration's version or already production's, otherwise ROLLBACK_DRIFT and
-- nothing changes. Safe to
-- run twice. Run with sql/rollback/run.sh, with the owner's approval (it changes what the live receptionist may do).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"), as #725, #731 and #732 do:
-- read committed, then the project's schema change lock, before the version check, so this rollback and #725's rollback (or
-- any other change to zella_ai_voice or zella_create_callback) never pass their checks together or wait on each other
-- in opposite orders (CodeAnt on #733)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; h text; a text; n integer; i integer;
  -- zella_create_callback, exact pairs [found, this file's result] (owner decision D-258: #725's versions too)
  cb_found constant text[] := array['f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8', 'da0bf254779526bd621399be81e823ed', '3a3e563f928e427288c628068d48d32d'];
  cb_mine constant text[] := array['0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403', '9285ad0b3f7c8b23739b5e597fdc54fc', '8786da222d317e0da57ee11fd81ede69'];
begin
  -- review 6200608422: with this file applied an emergency marks the call even for a business whose old emergency
  -- setting is off, and the destination check refuses while transfers are off. The old destination check would honor
  -- that marker, so the rollback waits while such a call is still in progress (not ended, from the last 4 hours). No
  -- call data is changed (DB-4); run it again once those calls have ended.
  if to_regprocedure('public.zella_emergencies_always_on()') is not null then
    select count(*) into n from public.calls c
      join public.ai_agents ag on ag.business_id = c.business_id and ag.is_default
      join public.ai_agent_configs cfg on cfg.agent_id = ag.id
     where c.escalation_reason = 'emergency' and c.ended_at is null and c.status in ('initiated', 'ringing', 'answered')
       and c.created_at > now() - interval '4 hours' and cfg.escalation_rules ->> 'emergency_enabled' = 'false';
    if n > 0 then
      raise exception 'ROLLBACK_BLOCKED: % emergency call(s) in progress for businesses whose old emergency setting is off; run the rollback again once they have ended', n;
    end if;
  end if;
  if to_regprocedure('public.zella_tool_refusal(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_tool_refusal(uuid,text)'))) <> 'c7e41d16e3cb1bd89edd9436d34a730d' then
    raise exception 'ROLLBACK_DRIFT: zella_tool_refusal(uuid,text) has changed since the migration';
  end if;
  -- exact pairs: this file's result comes back as the version it was made from (zella_ai_voice: production's before #678,
  -- or production's now with #678 and #725, owner decision D-258); a file applied on top of this one (#678, #725) makes
  -- another pair and is rolled back first
  for f in select * from (values
      ('public.zella_ai_tool(text,uuid,text,jsonb,text)', array['292cb59edd14074f69b90a74572ac16b'], array['37fffd49bbc55c118fd5afd38aa9d464']),
      ('public.zella_ai_voice(text,uuid,text,jsonb)', array['923639e65151324cdeb431e26367fea1', 'cf2dacc9d7958f11191ad1307821428c'],
       array['d1b0fa83bce646e586692ad4d95a442b', '45d405b31af1e3115ab2bbabd7ca8296'])) v(sig, prod, mine) loop
    h := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if h = any (f.prod) then continue; end if;
    i := array_position(f.mine, h);
    if i is null then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', f.sig, h; end if;
    select definition into a from public.zella_function_archive where migration = 'zella_tool_policy_shared' and signature = f.sig;
    if a is null or md5(a) <> f.prod[i] then raise exception 'ROLLBACK_DRIFT: the archived % is missing or changed', f.sig; end if;
    execute a;
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.prod[i] then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', f.sig; end if;
  end loop;
  -- zella_transfer_destination: back to the version archived (production's, or sql/zella_transfer_numbers_us.sql's)
  h := md5(pg_get_functiondef('public.zella_transfer_destination(text,text,text,text)'::regprocedure));
  if h in ('494efa7f173dd1bbb8598aa7fa09c76c', '0ea3527d90777272974bb2d83ec7eec6') then
    select definition into a from public.zella_function_archive where migration = 'zella_tool_policy_shared' and signature = 'public.zella_transfer_destination(text,text,text,text)';
    if a is null or md5(a) not in ('fdf4a4dabb2e55b1d82237c6be2deb9f', '9d3e7323b6afb696564d1fbad550ed9d') then
      raise exception 'ROLLBACK_DRIFT: the archived zella_transfer_destination is missing or changed';
    end if;
    execute a;
    if md5(pg_get_functiondef('public.zella_transfer_destination(text,text,text,text)'::regprocedure)) <> md5(a) then
      raise exception 'ROLLBACK_DRIFT: zella_transfer_destination was not restored exactly';
    end if;
  elsif h not in ('fdf4a4dabb2e55b1d82237c6be2deb9f', '9d3e7323b6afb696564d1fbad550ed9d') then
    raise exception 'ROLLBACK_DRIFT: zella_transfer_destination has changed since the migration (%)', h;
  end if;
  -- zella_create_callback: back to the version archived (production's, or sql/zella_contact_window.sql's)
  h := md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure));
  if h = any (cb_mine) then
    i := array_position(cb_mine, h);
    select definition into a from public.zella_function_archive where migration = 'zella_tool_policy_shared'
       and signature = 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)';
    if a is null or md5(a) <> cb_found[i] then
      raise exception 'ROLLBACK_DRIFT: the archived zella_create_callback is missing or changed';
    end if;
    execute a;
    if md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure)) <> md5(a) then
      raise exception 'ROLLBACK_DRIFT: zella_create_callback was not restored exactly';
    end if;
  elsif not (h = any (cb_found)) then
    raise exception 'ROLLBACK_DRIFT: zella_create_callback has changed since the migration (%)', h;
  end if;
  if to_regprocedure('public.zella_emergencies_always_on()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_emergencies_always_on()'))) <> 'db42a9faaea3d96ebdbb6cd6af751d18' then
    raise exception 'ROLLBACK_DRIFT: zella_emergencies_always_on() has changed since the migration';
  end if;
  drop function if exists public.zella_emergencies_always_on();
  drop function if exists public.zella_tool_refusal(uuid, text);
  delete from public.zella_function_archive where migration = 'zella_tool_policy_shared';
end $$;
commit;
