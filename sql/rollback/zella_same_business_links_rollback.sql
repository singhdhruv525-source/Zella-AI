-- Exact rollback of sql/zella_same_business_links.sql: drops every composite same-business key and parent index that
-- file recorded adding (public.zella_same_business_links), then the record table. Keys and indexes it did not add stay.
-- Safe to run twice. No data changes.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare r record;
begin
  if to_regclass('public.zella_same_business_links') is null then return; end if;
  for r in select * from public.zella_same_business_links where kind = 'constraint' loop
    if to_regclass('public.' || r.table_name) is not null then
      execute format('alter table public.%I drop constraint if exists %I', r.table_name, r.object_name);
    end if;
  end loop;
  for r in select * from public.zella_same_business_links where kind = 'index' loop
    execute format('drop index if exists public.%I', r.object_name);
  end loop;
  drop table public.zella_same_business_links;
end $$;
commit;
