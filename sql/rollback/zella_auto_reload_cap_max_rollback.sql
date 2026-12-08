-- Exact rollback of sql/zella_auto_reload_cap_max.sql (D-106): zella_auto_reload_save comes back from
-- zella_function_archive exactly as production had it (up to $100,000 for every business); zella_auto_reload_cap_max,
-- zella_auto_reload_cap_max_for, zella_admin_set_auto_reload_cap_max and the table auto_reload_cap_overrides are
-- dropped. Each function must be exactly the migration's version first, otherwise ROLLBACK_DRIFT and nothing changes.
-- While a Zella Voice owner's raised limit is saved for any business, nothing changes (OVERRIDES_SET): clear them
-- first with zella_admin_set_auto_reload_cap_max(business, null, reason), so no value is lost without someone deciding
-- it (DB-4). No saved auto reload setting is touched; the audit rows stay. Safe to run twice. Run it with
-- sql/rollback/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"), schema change lock first,
-- then the billing chain lock (the one order for every file)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
do $$
declare f record;
begin
  if to_regprocedure('public.zella_auto_reload_cap_max_for(uuid)') is null and to_regclass('public.auto_reload_cap_overrides') is null
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_auto_reload_cap_max') then
    raise notice 'zella_auto_reload_cap_max: already rolled back, nothing to do';
    return;
  end if;
  -- no raised limit can be saved between this check and the drop: a save in flight finishes first and is seen here,
  -- and one that starts later waits until the rollback ends (CodeAnt, PR #289)
  if to_regclass('public.auto_reload_cap_overrides') is not null then
    execute 'lock table public.auto_reload_cap_overrides in access exclusive mode';
  end if;
  if to_regclass('public.auto_reload_cap_overrides') is not null and exists (select 1 from public.auto_reload_cap_overrides) then
    raise exception 'OVERRIDES_SET: a Zella Voice owner raised the auto reload limit for some businesses; clear them first';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_auto_reload_cap_max_for(uuid)'))) is distinct from '3ef46658c72e6c79c8af06528ae5b7a6'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_auto_reload_cap_max(uuid)'))) is distinct from '6a25882804d52cb550ff05cac9455702'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_admin_set_auto_reload_cap_max(uuid,bigint,text)'))) is distinct from '0838d7605cf1a5912adfb29a4524cd9e' then
    raise exception 'ROLLBACK_DRIFT: a function zella_auto_reload_cap_max added has changed since';
  end if;
  for f in select signature, definition from public.zella_function_archive where migration = 'zella_auto_reload_cap_max' loop
    if md5(pg_get_functiondef(f.signature::regprocedure)) <> 'aa86e2cf3eb40d375c88bf1476d7199f' then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_auto_reload_cap_max', f.signature;
    end if;
    execute f.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_auto_reload_cap_max';
  drop function if exists public.zella_admin_set_auto_reload_cap_max(uuid, bigint, text);
  drop function if exists public.zella_auto_reload_cap_max(uuid);
  drop function if exists public.zella_auto_reload_cap_max_for(uuid);
  drop table if exists public.auto_reload_cap_overrides;
end $$;
commit;
