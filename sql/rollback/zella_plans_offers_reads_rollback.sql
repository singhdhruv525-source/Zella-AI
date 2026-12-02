-- Rollback of sql/zella_plans_offers_reads.sql: puts zella_admin_offers_page and zella_admin_plans_page back exactly as
-- archived and drops the four read functions it added. Read only functions: no data is touched (DB-4). Refuses
-- (ROLLBACK_DRIFT) if a page function is neither that file's version nor the one it replaced. Safe to run twice.
begin;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_admin_offers_page(jsonb)": ["4b3a6afd0a57a111027c317e9924ddfb", "7ce2dd7c10705cdf0b8229eda58ec692"],
    "public.zella_admin_plans_page(jsonb)": ["53f927fbde5f08c5acf7015c5bace588", "1858090d5e5d021dcdeadcb0b3583107"]
  }';
begin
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
