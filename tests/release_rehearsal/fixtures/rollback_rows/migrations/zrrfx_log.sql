-- Fixture: safe to run twice, the row has a fixed key
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_log (id int primary key, label text);
insert into public.zrrfx_log (id, label) values (1, 'applied') on conflict do nothing;
commit;
