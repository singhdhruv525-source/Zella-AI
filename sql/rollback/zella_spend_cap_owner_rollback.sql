-- Exact rollback of sql/zella_spend_cap_owner.sql (owner decision D-277): zella_auto_reload_save,
-- zella_auto_reload_cap_max_for and zella_admin_set_auto_reload_cap_max come back from zella_function_archive exactly
-- as production had them (D-106: only a Zella Voice owner raises the cap, at most $100,000); zella_owner_spend_cap_set
-- and the column auto_reload_cap_overrides.set_by_kind are dropped; the checks on auto_reload_cap_overrides.max_cap_cents
-- (1 to 10,000,000) and business_usage_preferences.spend_limit_cents (0 to 100,000,000) come back.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT     a function is not this file's version any more
--   OWNER_CAPS_SET     a business owner's spend cap is saved: without this file it would read as a Zella Voice owner's.
--                      A Zella Voice owner clears it first (zella_admin_set_auto_reload_cap_max(business, null, reason))
--                      or the owner decides, so no value is lost or relabeled without someone deciding it (DB-4)
--   OUT_OF_OLD_BOUNDS  a saved cap of 0 or above $100,000, an auto reload limit above $100,000, or a pay as you go
--                      limit above $1,000,000, which the old checks would refuse; the same: someone decides first
-- No auto reload setting is touched (one the owner lowered stays as they saved it); audit rows stay. Safe to run twice.
-- Run it with sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  mine constant jsonb := '{
    "public.zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)": "0f6f20c84de62c4cce4d385e3550fd91",
    "public.zella_auto_reload_cap_max_for(uuid)": "b12a7dc103b7a8f1b3ddadee63fc0b72",
    "public.zella_admin_set_auto_reload_cap_max(uuid,bigint,text)": "845045de6d1d91f54dcf8c90e5cc71b4"
  }';
begin
  if to_regprocedure('public.zella_owner_spend_cap_set(uuid,bigint)') is null
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_spend_cap_owner') then
    raise notice 'zella_spend_cap_owner: already rolled back, nothing to do';
    return;
  end if;
  -- no cap or limit can be saved between the checks and the change: a save in flight finishes first and is seen here
  lock table public.auto_reload_cap_overrides in access exclusive mode;
  lock table public.business_usage_preferences in access exclusive mode;
  lock table public.auto_reload_settings in exclusive mode;   -- reads go on; no auto reload limit is saved meanwhile
  if exists (select 1 from public.auto_reload_cap_overrides where set_by_kind = 'business_owner') then
    raise exception 'OWNER_CAPS_SET: a business owner saved their own spend cap; clear or decide on those first';
  end if;
  if exists (select 1 from public.auto_reload_cap_overrides where max_cap_cents < 1 or max_cap_cents > 10000000)
     or exists (select 1 from public.business_usage_preferences where spend_limit_cents > 100000000)
     -- a plan with no default lets auto reload save above $100,000 here; the old save refuses that (CodeAnt on #758)
     or exists (select 1 from public.auto_reload_settings where monthly_cap_cents > 10000000) then
    raise exception 'OUT_OF_OLD_BOUNDS: a saved cap or limit is outside what the old checks allow; decide on it first';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_owner_spend_cap_set(uuid,bigint)'))) is distinct from '66ea8be4f537ab8e503640221c3e3ef4' then
    raise exception 'ROLLBACK_DRIFT: zella_owner_spend_cap_set has changed since zella_spend_cap_owner';
  end if;
  for f in select signature from public.zella_function_archive where migration = 'zella_spend_cap_owner' loop
    if md5(pg_get_functiondef(f.signature::regprocedure)) is distinct from mine ->> f.signature then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_spend_cap_owner', f.signature;
    end if;
  end loop;
  if (select count(*) from public.zella_function_archive where migration = 'zella_spend_cap_owner') <> 3 then
    raise exception 'ROLLBACK_DRIFT: zella_spend_cap_owner''s archive does not hold the three functions it replaced';
  end if;
  for f in select signature, definition from public.zella_function_archive where migration = 'zella_spend_cap_owner' loop
    execute f.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_spend_cap_owner';
  drop function if exists public.zella_owner_spend_cap_set(uuid, bigint);
  alter table public.auto_reload_cap_overrides drop constraint if exists auto_reload_cap_overrides_set_by_kind_check;
  alter table public.auto_reload_cap_overrides drop column if exists set_by_kind;
  alter table public.auto_reload_cap_overrides drop constraint auto_reload_cap_overrides_max_cap_cents_check;
  alter table public.auto_reload_cap_overrides add constraint auto_reload_cap_overrides_max_cap_cents_check
    check (max_cap_cents > 0 and max_cap_cents <= 10000000);
  alter table public.business_usage_preferences drop constraint business_usage_preferences_spend_limit_cents_check;
  alter table public.business_usage_preferences add constraint business_usage_preferences_spend_limit_cents_check
    check (spend_limit_cents is null or spend_limit_cents between 0 and 100000000);
end $$;
commit;
