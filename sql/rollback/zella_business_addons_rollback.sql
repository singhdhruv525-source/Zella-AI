-- Rollback of sql/zella_business_addons.sql: drops the two triggers, the twelve functions, the row policy and the two
-- tables, leaving everything else exactly as before the migration.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT    a function is not the version zella_business_addons.sql made
--   ROLLBACK_BLOCKED  a business has an add-on row or a saved add-ons request: that is customer data and a rollback never
--                     deletes it (DB-4). The owner decides first.
-- Audit rows are never removed. setup_data.saved_steps.addons is only written with a saved request, so it can't exist
-- once this runs. Safe to run twice.
begin;

do $$
declare s text; v_data boolean;
  owned constant jsonb := '{
    "public.zella_addons_normalize(jsonb,integer)": "645942a2ba4b2c05d271e90ae7ddd617",
    "public.zella_addons_plan(uuid)": "a3c34d8ffbfba172c063a45a8f7079b6",
    "public.zella_addons_check(text,text,jsonb,text[],boolean)": "8cadb08121f15501c5dde0895dcb3544",
    "public.zella_business_addons_lines(uuid)": "98cf08e61f9f6bbfd5bbba92ccb4149a",
    "public.zella_business_addons_settle(uuid)": "306e851e4871761e4e6881befe0c093b",
    "public.zella_business_addons_period_end(uuid)": "907c5d3f00b10241459642a73f4c8f9e",
    "public.zella_addons_quote_build(uuid,jsonb,text)": "89039f061a93552c14d40b44c75bd3bd",
    "public.zella_admin_addons_quote(uuid,jsonb)": "561c4bf3efa952af6f35b8df2f36ddec",
    "public.zella_admin_setup_save_addons(uuid,jsonb,text)": "d3ef22c611edcd27806de73fb0bceafa",
    "public.zella_admin_business_addons_set(uuid,jsonb,text,text)": "aa14251a2d4cadba7ecee59734ded91f",
    "public.zella_business_addons_plan_trg()": "0bfc48bb1370a59f0acfd8d436a971e7",
    "public.zella_business_addons_live_trg()": "4c07d0a88a1367dedfce2f4d4321ed68"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_business_addons.sql', s;
    end if;
  end loop;
  if to_regclass('public.business_addons') is not null then
    execute 'select exists (select 1 from public.business_addons) or exists (select 1 from public.business_addon_requests)' into v_data;
    if v_data then raise exception 'ROLLBACK_BLOCKED: businesses have add-ons or saved add-on requests; the owner decides what happens to them first'; end if;
  end if;
end $$;

drop trigger if exists zella_business_addons_on_plan on public.business_plans;
drop trigger if exists zella_business_addons_on_live on public.businesses;
drop function if exists public.zella_admin_addons_quote(uuid, jsonb);
drop function if exists public.zella_admin_setup_save_addons(uuid, jsonb, text);
drop function if exists public.zella_admin_business_addons_set(uuid, jsonb, text, text);
drop function if exists public.zella_addons_quote_build(uuid, jsonb, text);
drop function if exists public.zella_business_addons_plan_trg();
drop function if exists public.zella_business_addons_live_trg();
drop function if exists public.zella_business_addons_period_end(uuid);
drop function if exists public.zella_business_addons_settle(uuid);
drop function if exists public.zella_business_addons_lines(uuid);
drop function if exists public.zella_addons_check(text, text, jsonb, text[], boolean);
drop function if exists public.zella_addons_plan(uuid);
drop function if exists public.zella_addons_normalize(jsonb, integer);
drop table if exists public.business_addon_requests;
drop table if exists public.business_addons;

commit;
