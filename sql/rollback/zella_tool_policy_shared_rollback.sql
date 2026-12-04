-- Undoes sql/zella_tool_policy_shared.sql exactly: zella_ai_tool and zella_ai_voice come back from
-- zella_function_archive (production's md5s) with their grants, zella_transfer_destination comes back to the version it
-- replaced (production's, or sql/zella_transfer_numbers_us.sql's), and zella_tool_refusal and zella_emergencies_always_on
-- are dropped (the CRM screens then show the business's own emergency setting again). After it a business
-- can again switch off report_emergency for the Brain, and the legacy message and transfer actions skip the policy.
-- Each must be the migration's version or already production's, otherwise ROLLBACK_DRIFT and nothing changes. Safe to
-- run twice. Run with sql/rollback/run.sh, with the owner's approval (it changes what the live receptionist may do).
begin;
do $$
declare f record; h text; a text;
begin
  if to_regprocedure('public.zella_tool_refusal(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_tool_refusal(uuid,text)'))) <> 'c7e41d16e3cb1bd89edd9436d34a730d' then
    raise exception 'ROLLBACK_DRIFT: zella_tool_refusal(uuid,text) has changed since the migration';
  end if;
  for f in select * from (values
      ('public.zella_ai_tool(text,uuid,text,jsonb,text)', '292cb59edd14074f69b90a74572ac16b', '37fffd49bbc55c118fd5afd38aa9d464'),
      ('public.zella_ai_voice(text,uuid,text,jsonb)', '923639e65151324cdeb431e26367fea1', 'c477a6fa23e5324f31a5fab49d85753f')) v(sig, prod, mine) loop
    h := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if h = f.prod then continue; end if;
    if h is distinct from f.mine then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', f.sig, h; end if;
    select definition into a from public.zella_function_archive where migration = 'zella_tool_policy_shared' and signature = f.sig;
    if a is null or md5(a) <> f.prod then raise exception 'ROLLBACK_DRIFT: the archived % is missing or changed', f.sig; end if;
    execute a;
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.prod then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', f.sig; end if;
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
  if to_regprocedure('public.zella_emergencies_always_on()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_emergencies_always_on()'))) <> 'db42a9faaea3d96ebdbb6cd6af751d18' then
    raise exception 'ROLLBACK_DRIFT: zella_emergencies_always_on() has changed since the migration';
  end if;
  drop function if exists public.zella_emergencies_always_on();
  drop function if exists public.zella_tool_refusal(uuid, text);
  delete from public.zella_function_archive where migration = 'zella_tool_policy_shared';
end $$;
commit;
