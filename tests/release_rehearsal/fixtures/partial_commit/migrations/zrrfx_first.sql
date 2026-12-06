-- Fixture (release rehearsal): one transaction, applies cleanly.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_first (id int primary key);
commit;
