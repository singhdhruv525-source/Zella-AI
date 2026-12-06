-- Fixture (release rehearsal): makes another table.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_new_t (id int);
commit;
