-- Undoes sql/zella_admin_businesses_page.sql: drops its one read only function, only if it is exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). Nothing else is touched; no data is changed. Safe to run twice.
-- The Businesses list then reads through the edge action businesses_list again (the web app falls back on its own).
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
  "public.zella_admin_businesses_page(jsonb)": "f3e985fec5d510ab19d1549ec26484f7"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_businesses_page(jsonb);
end $$;
commit;
