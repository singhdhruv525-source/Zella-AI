-- Rollback of sql/zella_plan_catalog_lock.sql: puts zella_plan_evaluate, zella_admin_plan_save, zella_admin_plan_get and
-- zella_billing_settings back exactly as archived (any price on any tier again, base and pro choosable, costs shown to
-- billing.view, the target margin default back), drops zella_plan_evaluate_internal and the catalog_version and request_hash columns.
-- Refuses (ROLLBACK_WOULD_LOSE_DATA) while a plan version records a catalog version, so no record is lost (DB-4), and
-- (ROLLBACK_DRIFT) if a function is neither that file's version nor the one it replaced. Locks business_plans and
-- custom_plan_requests against writes before those checks. Safe to run twice.
begin;

do $$
declare s text; d text; v_has boolean := false;
  known constant jsonb := '{
    "public.zella_plan_evaluate(jsonb)": ["0790d268193e351f5b651d22abc42d9d", "5600b52b78fae899728f2b7ec97b22d8"],
    "public.zella_admin_plan_save(uuid,jsonb,jsonb,text)": ["0a9ebb399b601fbfbbf996e4559a9ab7", "e06592d3128827673dc76ffe05ceee9d"],
    "public.zella_admin_plan_get(uuid)": ["27b42308c30f31f7cdf36980bc6c39b4", "65dfb563dfdadd48cdd2caef27e589e2"],
    "public.zella_billing_settings()": ["74ec2b0d21ed49411990429d5c9b6179", "6888ccdac714dde962f213c4f6aacf4a"]
  }';
begin
  -- a plan version or a Custom request committed while this runs waits until it ends, so it can't pass the checks below
  -- and then be dropped (DB-4); the locks block writes only, and only for this short transaction
  lock table public.business_plans in share row exclusive mode;
  if to_regclass('public.custom_plan_requests') is not null then execute 'lock table public.custom_plan_requests in share row exclusive mode'; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_plans' and column_name = 'catalog_version') then
    execute 'select exists (select 1 from public.business_plans where catalog_version is not null)' into v_has;
  end if;
  if to_regclass('public.custom_plan_requests') is not null and not v_has then
    execute 'select exists (select 1 from public.custom_plan_requests)' into v_has;
  end if;
  if v_has then raise exception 'ROLLBACK_WOULD_LOSE_DATA: plan versions record the price list version they were priced from'; end if;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_plan_catalog_lock.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_plan_catalog_lock' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_plan_catalog_lock';
end $$;

drop function if exists public.zella_admin_approvals_page(jsonb);
drop function if exists public.zella_admin_custom_plan_decide(uuid, text, text);
drop table if exists public.custom_plan_requests;
drop function if exists public.zella_plan_evaluate_internal(jsonb);
drop index if exists public.business_plans_catalog_version_idx;
alter table public.business_plans drop column if exists request_hash;
alter table public.business_plans drop column if exists catalog_version;

commit;
