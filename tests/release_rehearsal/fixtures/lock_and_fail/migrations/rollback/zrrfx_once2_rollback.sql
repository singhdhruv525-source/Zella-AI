-- Fixture (release rehearsal): undoes zrrfx_once2.sql.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop table if exists public.zrrfx_once2;
commit;
