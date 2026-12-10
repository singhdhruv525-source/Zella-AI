-- Rollback of sql/zella_business_addons.sql: puts zella_plan_limits back exactly as archived, drops the three triggers,
-- the nineteen functions, the row policy and the three tables, leaving everything else exactly as before the migration.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT    a function is not the version zella_business_addons.sql made
--   ROLLBACK_BLOCKED  a business has an add-on row, a saved add-ons request or an add-ons notice: that is customer data
--                     and a rollback never deletes it (DB-4). The owner decides first.
-- Number orders and pack grants an add-on made stay (they are records of their own flows). Audit rows are never removed. setup_data.saved_steps.addons is only written with a saved request, so it can't exist
-- once this runs. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; v_data boolean; d text;
  plan_limits constant text[] := array['8c445bf24273abe4971faba3bab53432', 'e4eeff5513172db1ace23dfec64ecfc8'];
  owned constant jsonb := '{
    "public.zella_addons_normalize(jsonb,integer)": "8c6a27a90c54217d546114977fc5791f",
    "public.zella_addons_plan(uuid)": "a3c34d8ffbfba172c063a45a8f7079b6",
    "public.zella_addons_check(text,text,jsonb,text[],boolean)": "fd487b2750674d7d5a42cf4ec60e1b00",
    "public.zella_business_addons_lines(uuid)": "98cf08e61f9f6bbfd5bbba92ccb4149a",
    "public.zella_business_addons_settle(uuid)": "306e851e4871761e4e6881befe0c093b",
    "public.zella_business_addons_period_end(uuid)": "907c5d3f00b10241459642a73f4c8f9e",
    "public.zella_addons_quote_build(uuid,jsonb,text)": "0625c1240a90f1af4a727c7c577c564e",
    "public.zella_admin_addons_quote(uuid,jsonb)": "561c4bf3efa952af6f35b8df2f36ddec",
    "public.zella_admin_setup_save_addons(uuid,jsonb,text)": "7f16f8e4b06e980372abc48aa863ff61",
    "public.zella_admin_business_addons_set(uuid,jsonb,text,text)": "0cdd4ee32d8493802cf3e155e8686fff",
    "public.zella_business_addons_plan_trg()": "51a593c361f170a895aede4a1e3a7209",
    "public.zella_addons_numbers(jsonb)": "0b453007adddd3616315077b5da62563",
    "public.zella_business_addons_extra(uuid,text)": "9d0d2787a03944e9f27e066c6276fecd",
    "public.zella_addons_request_numbers(uuid,uuid,jsonb,text)": "f0b8d2bcf3aaffeca28fd1a0de901e7a",
    "public.zella_addons_flag_limit(uuid,text,integer,integer,timestamp with time zone)": "1cb62c56bcdb5d71a221ead0e0e01562",
    "public.zella_addons_resolve_limit(uuid,text,timestamp with time zone)": "1393668ceeb862fd99a4e0ab774514a2",
    "public.zella_business_addons_grant_packs(uuid,uuid)": "892e7a7ec19d74d2f3d6d80713a4c53e",
    "public.zella_business_addons_period_trg()": "035a8e3315db29241c651a2d4c84d15b",
    "public.zella_business_addons_live_trg()": "9c873f69bf57f957c5331512c96f5d78",
    "public.zella_addons_number_live(uuid)": "99d8fc1ed3502bd77ed48031797082e1",
    "public.zella_addons_number_orders_sync(uuid,uuid,integer)": "a0306c2814db50197175aea8fb0cbcdf",
    "public.zella_addons_number_changes(jsonb,jsonb,jsonb,integer)": "dabcee58f43e2793bf77caff0a61c435"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_business_addons.sql', s;
    end if;
  end loop;
  if md5(pg_get_functiondef('public.zella_plan_limits(uuid)'::regprocedure)) <> all (plan_limits) then
    raise exception 'ROLLBACK_DRIFT: public.zella_plan_limits(uuid) is not the version zella_business_addons.sql made';
  end if;
  if md5(pg_get_functiondef('public.zella_plan_limits(uuid)'::regprocedure)) = plan_limits[2]
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_business_addons' and signature = 'public.zella_plan_limits(uuid)'
                      and definition_md5 = plan_limits[1]) then
    raise exception 'ROLLBACK_DRIFT: the archived zella_plan_limits is missing';
  end if;
  if to_regclass('public.business_addons') is not null then
    -- a save committed while this runs waits until it ends, so it can't pass the check below and then be dropped (DB-4)
    lock table public.business_addons, public.business_addon_requests, public.business_addon_notices in exclusive mode;
    execute 'select exists (select 1 from public.business_addons) or exists (select 1 from public.business_addon_requests)
               or exists (select 1 from public.business_addon_notices)' into v_data;
    if v_data then raise exception 'ROLLBACK_BLOCKED: businesses have add-ons or saved add-on requests; the owner decides what happens to them first'; end if;
  end if;
  -- zella_plan_limits back to production's version, then its archive row is removed (it belongs to this file)
  select definition into d from public.zella_function_archive where migration = 'zella_business_addons' and signature = 'public.zella_plan_limits(uuid)';
  if d is not null then
    execute d;
    delete from public.zella_function_archive where migration = 'zella_business_addons' and signature = 'public.zella_plan_limits(uuid)';
  end if;
end $$;

drop trigger if exists zella_business_addons_on_plan on public.business_plans;
drop trigger if exists zella_business_addons_on_period on public.billing_periods;
drop trigger if exists zella_business_addons_on_live on public.businesses;
drop function if exists public.zella_admin_addons_quote(uuid, jsonb);
drop function if exists public.zella_admin_setup_save_addons(uuid, jsonb, text);
drop function if exists public.zella_admin_business_addons_set(uuid, jsonb, text, text);
drop function if exists public.zella_addons_quote_build(uuid, jsonb, text);
drop function if exists public.zella_business_addons_plan_trg();
drop function if exists public.zella_business_addons_live_trg();
drop function if exists public.zella_business_addons_period_trg();
drop function if exists public.zella_business_addons_grant_packs(uuid, uuid);
drop function if exists public.zella_addons_flag_limit(uuid, text, integer, integer, timestamptz);
drop function if exists public.zella_addons_resolve_limit(uuid, text, timestamptz);
drop function if exists public.zella_addons_request_numbers(uuid, uuid, jsonb, text);
drop function if exists public.zella_addons_number_orders_sync(uuid, uuid, integer);
drop function if exists public.zella_addons_number_changes(jsonb, jsonb, jsonb, integer);
drop function if exists public.zella_addons_number_live(uuid);
drop function if exists public.zella_business_addons_extra(uuid, text);
drop function if exists public.zella_addons_numbers(jsonb);
drop function if exists public.zella_business_addons_period_end(uuid);
drop function if exists public.zella_business_addons_settle(uuid);
drop function if exists public.zella_business_addons_lines(uuid);
drop function if exists public.zella_addons_check(text, text, jsonb, text[], boolean);
drop function if exists public.zella_addons_plan(uuid);
drop function if exists public.zella_addons_normalize(jsonb, integer);
drop table if exists public.business_addon_notices;
drop table if exists public.business_addon_requests;
drop table if exists public.business_addons;

commit;
