-- Fixture (release rehearsal): undoes zrrfx_set.sql.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop view if exists public.zrrfx_sv;
drop table if exists public.zrrfx_st;
commit;
