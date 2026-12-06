-- Fixture (release rehearsal): undoes zrrfx_new.sql exactly.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrfx_new_t;
commit;
