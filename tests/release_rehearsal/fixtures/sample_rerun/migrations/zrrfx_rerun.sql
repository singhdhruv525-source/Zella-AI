-- Fixture: its first run changes nothing in the sample data; every later run renames business A's customer (the change
-- to catch on the second run)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_marker (x int primary key);
update public.customers set name = name || ' again' where id = '5a5a0000-0000-4000-8000-0000000000a1'
   and exists (select 1 from public.zrrfx_marker);
insert into public.zrrfx_marker values (1) on conflict do nothing;
commit;
