-- Fixture (release rehearsal): undoes zrrfx_body.sql.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_body_note();
drop table if exists public.zrrfx_body;
commit;
