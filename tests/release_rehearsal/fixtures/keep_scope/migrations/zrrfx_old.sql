-- Fixture (release rehearsal): makes a table.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_old_t (id int);
commit;
