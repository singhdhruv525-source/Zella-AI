-- Fixture: its first run changes nothing in the sample data; every later run renames business A's customer (the change
-- to catch on the second run)
create table if not exists public.zrrfx_marker (x int primary key);
update public.customers set name = name || ' again' where id = '5a5a0000-0000-4000-8000-0000000000a1'
   and exists (select 1 from public.zrrfx_marker);
insert into public.zrrfx_marker values (1) on conflict do nothing;
