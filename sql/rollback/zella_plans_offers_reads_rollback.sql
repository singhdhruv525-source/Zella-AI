-- Rollback of sql/zella_plans_offers_reads.sql: puts zella_admin_offers_page and zella_admin_plans_page back exactly as
-- archived and drops the four read functions it added. Read only functions: no data is touched (DB-4). Refuses
-- (ROLLBACK_DRIFT), before changing anything, if a page function is neither that file's version nor the one it replaced,
-- or a read function it added is present but no longer exactly that file's (a later change would be dropped). Absent
-- read functions are fine, so it is safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_admin_offers_page(jsonb)": ["b45907a3b1ed4eaf4937c131e554315f", "4c57d0773fadb8b1321f4b38d8f96c38"],
    "public.zella_admin_plans_page(jsonb)": ["53f927fbde5f08c5acf7015c5bace588", "1858090d5e5d021dcdeadcb0b3583107"]
  }';
  owned constant jsonb := '{
    "public.zella_plan_catalog_differences(public.business_plans)": "4f25b6c88681b37238fbc97c7e854449",
    "public.zella_business_pricing_summary(uuid)": "b4acbf600d7398bfce98e6b117f5f890",
    "public.zella_business_pricing_flags(text)": "9d50974369857877d76e1dea2c99bed3",
    "public.zella_admin_business_pricing_page(jsonb)": "9e12eb84692087d996fbbf60893e1f64"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_plans_offers_reads.sql made it', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_plans_offers_reads.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_plans_offers_reads' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_plans_offers_reads';
end $$;

drop function if exists public.zella_admin_business_pricing_page(jsonb);
drop function if exists public.zella_business_pricing_flags(text);
drop function if exists public.zella_business_pricing_summary(uuid);
drop function if exists public.zella_plan_catalog_differences(public.business_plans);

commit;
