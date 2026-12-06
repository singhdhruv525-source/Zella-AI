-- Fixture (release rehearsal): undoes zrrfx_bump.sql.
begin;
drop table if exists public.zrrfx_bump;
commit;
