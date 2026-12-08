-- Undoes sql/zella_admin_plans_page.sql: drops its two read only functions, only if both are exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). No table, row, column or grant on anything else is touched;
-- plans, offers, subscriptions and audit rows stay as they are (DB-4). Safe to run twice. The Plans page then reads
-- through the edge actions plans_list and business_plans_list again.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_plans_page(jsonb)": "2a8cb5af336f389d61503bc0f665905b",
  "public.zella_admin_offers_page(jsonb)": "b45907a3b1ed4eaf4937c131e554315f"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_offers_page(jsonb);
  drop function if exists public.zella_admin_plans_page(jsonb);
end $$;
commit;
